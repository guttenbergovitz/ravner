defmodule Ravner.Vulns.ThreatCache do
  @moduledoc """
  Persisted cache for KEV and EPSS, so a scan does not download the whole KEV
  catalogue and query FIRST on every run.

    * KEV: one catalogue row, fresh for 26 hours (a daily refresh runs in between).
      If it is older and the download fails, the caller gets an error and reports
      `unknown`. A stale catalogue is not used: a CVE missing from it could have
      been added since, and treating that as `not_listed` would be wrong.
    * EPSS: per CVE, fresh for 24 hours. Only the CVEs without a fresh score are
      requested. A CVE FIRST has no row for is not cached, so it is asked again.
  """

  import Ecto.Query

  alias Ravner.Repo
  alias Ravner.Vulns.{Epss, EpssEntry, Kev, ThreatIntelEntry}

  @kev_source "kev"
  @kev_ttl_hours 26
  @epss_ttl_hours 24

  @doc "KEV catalogue from cache when fresh, otherwise downloaded and cached."
  @spec kev(keyword()) :: {:ok, Kev.t()} | {:error, term()}
  def kev(opts \\ []) do
    now = DateTime.utc_now()
    cached = Repo.get_by(ThreatIntelEntry, source: @kev_source)

    if cached && fresh?(cached.fetched_at, now, @kev_ttl_hours) do
      Kev.parse(cached.payload)
    else
      case Kev.fetch_raw(opts) do
        {:ok, raw} ->
          store_kev(raw, now)
          Kev.parse(raw)

        {:error, reason} when is_nil(cached) ->
          {:error, reason}

        {:error, reason} ->
          {:error, {:stale_catalogue, reason}}
      end
    end
  end

  @doc "Refreshes the KEV catalogue from the network. Used by the daily worker."
  @spec refresh_kev(keyword()) :: {:ok, Kev.t()} | {:error, term()}
  def refresh_kev(opts \\ []) do
    with {:ok, raw} <- Kev.fetch_raw(opts),
         {:ok, cat} <- Kev.parse(raw) do
      store_kev(raw, DateTime.utc_now())
      {:ok, cat}
    end
  end

  @doc """
  EPSS result for the CVE ids, in the same shape as `Epss.fetch/2`. Fresh cached
  scores are used; the rest are fetched and cached.
  """
  @spec epss([String.t()], keyword()) :: Epss.result()
  def epss(cve_ids, opts \\ []) do
    now = DateTime.utc_now()
    ids = cve_ids |> Enum.map(&String.upcase/1) |> Enum.uniq()

    cutoff = DateTime.add(now, -@epss_ttl_hours * 3600, :second)

    cached =
      Repo.all(from e in EpssEntry, where: e.cve_id in ^ids and e.fetched_at > ^cutoff)

    cached_scores =
      Map.new(cached, fn e ->
        {e.cve_id, %{epss: e.epss, percentile: e.percentile, date: e.score_date}}
      end)

    missing = ids -- Map.keys(cached_scores)
    fetched = Epss.fetch(missing, opts)

    store_epss(fetched.scores, now)

    %{
      scores: Map.merge(cached_scores, fetched.scores),
      unavailable: fetched.unavailable,
      error: fetched.error
    }
  end

  defp store_kev(raw, now) do
    attrs = %{source: @kev_source, payload: raw, fetched_at: now}

    %ThreatIntelEntry{}
    |> ThreatIntelEntry.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:payload, :fetched_at, :updated_at]},
      conflict_target: :source
    )
  end

  defp store_epss(scores, _now) when map_size(scores) == 0, do: {0, nil}

  defp store_epss(scores, now) do
    rows =
      Enum.map(scores, fn {cve, s} ->
        %{
          cve_id: cve,
          epss: s.epss,
          percentile: s.percentile,
          score_date: s.date,
          fetched_at: now,
          inserted_at: now,
          updated_at: now
        }
      end)

    Repo.insert_all(EpssEntry, rows,
      on_conflict: {:replace, [:epss, :percentile, :score_date, :fetched_at, :updated_at]},
      conflict_target: :cve_id
    )
  end

  defp fresh?(fetched_at, now, hours) do
    DateTime.diff(now, fetched_at, :second) < hours * 3600
  end
end
