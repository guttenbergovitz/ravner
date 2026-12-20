defmodule Ravner.Vulns.Lookup do
  @moduledoc """
  Runs the vulnerability sources for lockfile queries and merges the results.

  Order: OSV (batch, all queries) → NVD (enrich CVE ids found so far) → GHSA
  (per query). Each source can fail without losing the others. Every gap is
  returned in `notes`, so a finding list is never presented as complete when a
  source was skipped:

    * OSV failed: the whole run fails (it is the only batch source).
    * OSV pages truncated for some queries.
    * NVD rate limited: CVEs not enriched are listed.
    * GHSA rate limited or failed for some queries.

  Options: `:osv`, `:nvd`, `:ghsa` (keyword lists passed to each client, so tests
  can inject `:post` / `:get`), `:nvd_enabled` (default true), `:ghsa_enabled`
  (default true; GHSA needs no token but is rate limited without one).
  """

  alias Ravner.Vulns.{Finding, Ghsa, Nvd, Osv, Threat, ThreatCache}

  @type query :: {String.t(), String.t(), String.t()}

  @doc """
  Returns `{:ok, %{query => [Finding]}, notes}` when every source answered, or
  `{:partial, %{query => [Finding]}, notes, failed_count}` when some queries
  could not be checked against GHSA. Their earlier findings must not be treated as gone.
  Returns `{:error, reason}` when OSV fails.
  """
  @spec run([query()], keyword()) ::
          {:ok, %{query() => [Finding.t()]}, [String.t()]}
          | {:partial, %{query() => [Finding.t()]}, [String.t()], pos_integer()}
          | {:error, term()}
  def run(queries, opts \\ []) do
    with {:ok, osv, osv_truncated} <- Osv.fetch(queries, Keyword.get(opts, :osv, [])) do
      notes = truncation_notes(osv_truncated)

      osv_findings = Map.new(osv, fn {q, fs} -> {q, fs} end)
      {osv_findings, nvd_notes} = enrich_with_nvd(osv_findings, opts)
      {ghsa_findings, ghsa_notes, ghsa_failed} = ghsa(queries, opts)

      merged =
        Map.new(queries, fn q ->
          {q, Finding.merge(Map.get(osv_findings, q, []) ++ Map.get(ghsa_findings, q, []))}
        end)

      {merged, threat_notes} = threat(merged, opts)

      all_notes = notes ++ nvd_notes ++ ghsa_notes ++ threat_notes

      case ghsa_failed do
        [] -> {:ok, merged, all_notes}
        failed -> {:partial, merged, all_notes, length(failed)}
      end
    end
  end

  # KEV and EPSS. A failure here degrades the exploitation fields; it does not fail the run.
  defp threat(merged, opts) do
    if Keyword.get(opts, :threat_enabled, true) do
      cves =
        merged
        |> Map.values()
        |> List.flatten()
        |> Enum.map(& &1.cve)
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()

      kev = ThreatCache.kev(Keyword.get(opts, :kev, []))
      epss = ThreatCache.epss(cves, Keyword.get(opts, :epss, []))

      enriched = Map.new(merged, fn {q, fs} -> {q, Threat.enrich(fs, kev, epss)} end)
      {enriched, Threat.notes(kev, epss)}
    else
      {merged, ["exploitation data (KEV, EPSS) not checked"]}
    end
  end

  defp truncation_notes([]), do: []

  defp truncation_notes(queries) do
    ["OSV paging stopped for #{length(queries)} queries: results are incomplete for them"]
  end

  defp enrich_with_nvd(findings, opts) do
    if Keyword.get(opts, :nvd_enabled, true) do
      ids =
        findings
        |> Map.values()
        |> List.flatten()
        |> Enum.map(& &1.cve)
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()

      case Nvd.fetch(ids, Keyword.get(opts, :nvd, [])) do
        {:ok, records, missing} ->
          {apply_nvd(findings, records), nvd_missing_note(missing)}

        {:ok, records, missing, :rate_limited} ->
          {apply_nvd(findings, records),
           ["NVD rate limited: not enriched: " <> Enum.join(missing, ", ")]}
      end
    else
      {findings, ["NVD enrichment disabled: scores are OSV or GHSA values only"]}
    end
  end

  defp apply_nvd(findings, records) do
    Map.new(findings, fn {q, fs} -> {q, Nvd.enrich(fs, records)} end)
  end

  defp nvd_missing_note([]), do: []
  defp nvd_missing_note(missing), do: ["NVD has no record for: " <> Enum.join(missing, ", ")]

  defp ghsa(queries, opts) do
    if Keyword.get(opts, :ghsa_enabled, true) do
      case Ghsa.fetch(queries, Keyword.get(opts, :ghsa, [])) do
        {:ok, results, failed} ->
          {results, failed_note(failed), failed}

        {:ok, results, failed, :rate_limited} ->
          {results,
           [
             "GHSA rate limited: no advisories for " <>
               Enum.map_join(failed, ", ", &elem(&1, 1))
           ], failed}
      end
    else
      {%{}, ["GHSA disabled: no GitHub advisory data"], []}
    end
  end

  defp failed_note([]), do: []

  defp failed_note(failed),
    do: ["GHSA failed for: " <> Enum.map_join(failed, ", ", &elem(&1, 1))]
end
