defmodule Ravner.Vulns.Threat do
  @moduledoc """
  Adds exploitation data to findings: CISA KEV status and FIRST EPSS score.

  Each field carries an explicit state, so an absent value is never read as a
  zero:

    * `kev_status`: `"listed"`, `"not_listed"`, `"unknown"` (catalogue not
      readable), or `"no_cve"` (KEV is keyed by CVE; a GHSA-only finding cannot be
      checked).
    * `epss_status`: `"ok"`, `"missing"` (FIRST has no row for the CVE),
      `"unavailable"` (the request for it failed), or `"no_cve"`.

  `notes/2` returns a line for every degraded source, so the report can say what
  was not checked.
  """

  alias Ravner.Vulns.{Epss, Finding, Kev}

  @doc """
  Enriches `findings` from `kev` (`{:ok, %Kev{}} | {:error, _}`) and `epss`
  (an `Epss.fetch/2` result).
  """
  @spec enrich([Finding.t()], {:ok, Kev.t()} | {:error, term()}, Epss.result()) :: [Finding.t()]
  def enrich(findings, kev, epss) do
    Enum.map(findings, fn f ->
      {kev_status, entry} = kev_state(kev, f.cve)
      {epss_status, score} = epss_state(epss, f.cve)

      %{
        f
        | kev_status: kev_status,
          kev_entry: entry,
          epss_status: epss_status,
          epss_score: score && score.epss,
          epss_percentile: score && score.percentile,
          epss_date: score && score.date
      }
    end)
  end

  @doc "One note per degraded source, empty when every CVE was checked."
  @spec notes({:ok, Kev.t()} | {:error, term()}, Epss.result()) :: [String.t()]
  def notes(kev, epss) do
    kev_note =
      case kev do
        {:ok, _} ->
          []

        {:error, reason} ->
          ["CISA KEV catalogue unavailable (#{inspect(reason)}): exploitation status unknown"]
      end

    epss_note =
      case epss.unavailable do
        [] -> []
        ids -> ["EPSS unavailable for #{length(ids)} CVEs: probability unknown, not zero"]
      end

    kev_note ++ epss_note
  end

  defp kev_state(_kev, nil), do: {"no_cve", nil}

  defp kev_state(kev, cve) do
    case Kev.status(kev, cve) do
      {:listed, entry} -> {"listed", entry}
      :not_listed -> {"not_listed", nil}
      :unknown -> {"unknown", nil}
    end
  end

  defp epss_state(_epss, nil), do: {"no_cve", nil}

  defp epss_state(epss, cve) do
    case Epss.state(epss, cve) do
      {:ok, score} -> {"ok", score}
      :missing -> {"missing", nil}
      :unavailable -> {"unavailable", nil}
    end
  end
end
