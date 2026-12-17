defmodule Ravner.Scans.Coverage do
  @moduledoc """
  Per-scan coverage record for surface (domain) scans.

  A scan result is only as trustworthy as the phases that actually ran. This module
  turns the per-phase status into the two values the product shows:

    * `reliability` — `complete` | `partial` | `unverified` | `legacy`.
    * `vulnerabilities_measured?` — whether a zero vulnerability count means
      "checked and nothing found" rather than "not checked".

  Coverage map shape (string keys, stored as jsonb):

      %{
        "mode" => "light" | "heavy",
        "phases" => %{
          "cve" => %{"status" => "ok" | "unverified" | "skipped" | "error",
                     "checked" => 3, "unmeasured" => [%{"name" => ..., "reason" => ...}],
                     "reason" => "..."},
          ...
        }
      }

  Phase status meanings:
    * `ok` — the phase ran and its result is a measurement.
    * `unverified` — the phase ran but had nothing it could check.
    * `skipped` — the phase was turned off.
    * `error` — the phase failed; its absence of findings is not evidence.
  """

  # The phase that decides whether vulnerability counts are a measurement.
  @critical %{"light" => "cve", "heavy" => "scanner"}

  @doc "Reliability label for a stored coverage map. `nil` means a scan from before coverage was recorded."
  @spec reliability(map() | nil) :: String.t()
  def reliability(nil), do: "legacy"

  def reliability(%{"mode" => mode, "phases" => phases}) when is_map(phases) do
    critical = Map.get(@critical, mode)
    critical_status = get_in(phases, [critical, "status"])

    cond do
      critical_status in ["unverified", "error"] or is_nil(critical_status) ->
        "unverified"

      Enum.any?(phases, fn {_name, p} -> phase_incomplete?(p) end) ->
        "partial"

      true ->
        "complete"
    end
  end

  def reliability(_), do: "legacy"

  @doc "True when the critical phase for the scan's mode produced a measurement."
  @spec vulnerabilities_measured?(map() | nil) :: boolean()
  def vulnerabilities_measured?(nil), do: false

  def vulnerabilities_measured?(%{"mode" => mode, "phases" => phases}) when is_map(phases) do
    get_in(phases, [Map.get(@critical, mode), "status"]) == "ok"
  end

  def vulnerabilities_measured?(_), do: false

  @doc "Human-readable list of the gaps in a coverage map, for tooltips and summaries."
  @spec gaps(map() | nil) :: [String.t()]
  def gaps(nil), do: ["scan recorded before coverage tracking"]

  def gaps(%{"phases" => phases}) when is_map(phases) do
    for {name, p} <- phases, phase_incomplete?(p) do
      case p do
        %{"status" => status} = m when status != "ok" ->
          "#{name}: #{status}#{if m["reason"], do: " (#{m["reason"]})", else: ""}"

        %{"unmeasured" => [_ | _] = items} ->
          "#{name}: #{length(items)} not measured"

        _ ->
          "#{name}: incomplete"
      end
    end
  end

  def gaps(_), do: ["coverage not recorded"]

  defp phase_incomplete?(%{"status" => status}) when status != "ok", do: true
  defp phase_incomplete?(%{"unmeasured" => [_ | _]}), do: true
  defp phase_incomplete?(_), do: false
end
