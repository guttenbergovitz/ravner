defmodule Ravner.Vulns.Finding do
  @moduledoc """
  One vulnerability affecting one package version, normalised across sources
  (OSV, NVD, GHSA).

  `sources` lists every source that reported it; a finding seen by two sources
  is one finding, not two. `cve` is the canonical CVE id when one exists, and
  findings are merged on it (falling back to the source id).

  Score precedence when sources disagree: NVD, then GHSA, then OSV. The score
  and vector of the chosen source are kept with that source named in
  `score_source`, so a reader can see where the number came from.
  """

  @enforce_keys [:id]
  defstruct id: nil,
            cve: nil,
            aliases: [],
            ecosystem: nil,
            package: nil,
            version: nil,
            summary: nil,
            severity: nil,
            cvss_score: nil,
            cvss_vector: nil,
            score_source: nil,
            fixed_versions: [],
            sources: [],
            references: [],
            kev_status: nil,
            kev_entry: nil,
            epss_score: nil,
            epss_percentile: nil,
            epss_date: nil,
            epss_status: nil

  @type t :: %__MODULE__{}

  @score_precedence ["nvd", "ghsa", "osv"]

  @doc "Merges findings that describe the same vulnerability (same CVE, or same id)."
  @spec merge([t()]) :: [t()]
  def merge(findings) do
    findings
    |> Enum.group_by(&key/1)
    |> Enum.map(fn {_key, group} -> combine(group) end)
    |> Enum.sort_by(&{&1.ecosystem, &1.package, &1.version, &1.id})
  end

  defp key(%__MODULE__{cve: cve}) when is_binary(cve), do: {:cve, cve, nil}
  defp key(%__MODULE__{id: id, ecosystem: e, package: p, version: v}), do: {:id, id, {e, p, v}}

  defp combine([only]), do: normalise_sources(only)

  defp combine(group) do
    # Package fields come from a finding that names the package (OSV/GHSA), never from a CVE-only record.
    base = Enum.find(group, &(&1.package != nil)) || hd(group)

    sources = group |> Enum.flat_map(& &1.sources) |> Enum.uniq() |> Enum.sort()
    scored = best_score(group)

    %{
      base
      | id: pick_id(group),
        cve: Enum.find_value(group, & &1.cve),
        aliases: group |> Enum.flat_map(& &1.aliases) |> Enum.uniq() |> Enum.sort(),
        summary: Enum.find_value(group, & &1.summary),
        fixed_versions: group |> Enum.flat_map(& &1.fixed_versions) |> Enum.uniq() |> Enum.sort(),
        references: group |> Enum.flat_map(& &1.references) |> Enum.uniq(),
        sources: sources,
        cvss_score: scored.cvss_score,
        cvss_vector: scored.cvss_vector,
        score_source: scored.score_source,
        severity: severity_for(scored.cvss_score, group)
    }
  end

  defp normalise_sources(f), do: %{f | sources: Enum.sort(Enum.uniq(f.sources))}

  # Prefer a CVE-style id as the display id.
  defp pick_id(group) do
    Enum.find_value(group, fn f -> if f.cve, do: f.cve end) || hd(group).id
  end

  # The first finding, by source precedence, that carries a score. Its
  # score_source is the source that reported that score.
  defp best_score(group) do
    ranked = Enum.sort_by(group, &source_rank/1)

    case Enum.find(ranked, &(&1.cvss_score != nil)) do
      nil -> %{cvss_score: nil, cvss_vector: nil, score_source: nil}
      f -> %{cvss_score: f.cvss_score, cvss_vector: f.cvss_vector, score_source: f.score_source}
    end
  end

  defp source_rank(f) do
    Enum.find_index(@score_precedence, &(&1 in f.sources)) || length(@score_precedence)
  end

  defp severity_for(score, _group) when is_number(score), do: band(score)
  defp severity_for(_score, group), do: group_severity(group)

  defp group_severity(group), do: Enum.find_value(group, & &1.severity)

  defp band(score) when score == 0, do: "none"
  defp band(score) when score < 4.0, do: "low"
  defp band(score) when score < 7.0, do: "medium"
  defp band(score) when score < 9.0, do: "high"
  defp band(_score), do: "critical"
end
