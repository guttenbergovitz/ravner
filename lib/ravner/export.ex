defmodule Ravner.Export do
  @moduledoc """
  Exports a vulnerability evaluation as JSON, CSV, Markdown or SARIF 2.1.0.

  Input is the list of `Ravner.Vulns.Finding` and the map returned by
  `Ravner.Policy.evaluate/3`. A finding with no decision is exported as
  `UNEVALUATED`, never as `ALLOW`. Silence must not read as a pass.

  Rows are sorted by decision (BLOCK, REVIEW, UNEVALUATED, ALLOW), then by
  severity and package, so the same input gives the same output.

  CSV cells that start with `= + - @` (or a tab or CR) are prefixed with `'`.
  Otherwise a spreadsheet would run them as formulas.

  Port of angry-turnip `internal/policy/sarif.go` and `internal/export`, on the
  Ravner finding and policy shapes.
  """

  alias Ravner.Vulns.Finding

  @decision_order %{"BLOCK" => 0, "REVIEW" => 1, "UNEVALUATED" => 2, "ALLOW" => 3}
  @severity_order %{"critical" => 0, "high" => 1, "medium" => 2, "low" => 3}
  @csv_headers ~w(decision severity cve package ecosystem version cvss_score kev epss_score matched_rule accepted_risk exception fixed_versions sources reasons finding_key)

  @doc """
  Builds the report rows. Each row is a plain map with string keys so every
  writer uses the same data.
  """
  @spec rows([Finding.t()], map()) :: [map()]
  def rows(findings, evaluation) do
    by_key = Map.new(Map.get(evaluation, :decisions, []), &{&1.finding, &1})

    findings
    |> Enum.map(fn f ->
      key = Ravner.Policy.finding_key(f)

      case Map.get(by_key, key) do
        nil ->
          row(f, key, "UNEVALUATED", nil, false, nil, [
            "no policy decision was recorded for this finding"
          ])

        d ->
          row(f, key, d.decision, d.matched_rule, d.accepted_risk, d.exception, d.reasons)
      end
    end)
    |> Enum.sort_by(
      &{@decision_order[&1["decision"]], @severity_order[&1["severity"]] || 9, &1["package"],
       &1["version"]}
    )
  end

  defp row(f, key, decision, rule, accepted, exception, reasons) do
    %{
      "decision" => decision,
      "severity" => f.severity,
      "cve" => f.cve,
      "id" => f.id,
      "package" => f.package,
      "ecosystem" => f.ecosystem,
      "version" => f.version,
      "cvss_score" => f.cvss_score,
      "kev" => f.kev_status,
      "kev_due_date" => kev_due_date(f),
      "epss_score" => f.epss_score,
      "matched_rule" => rule,
      "accepted_risk" => accepted,
      "exception" => exception,
      "fixed_versions" => f.fixed_versions || [],
      "sources" => f.sources || [],
      "summary" => f.summary,
      "reasons" => reasons,
      "finding_key" => key
    }
  end

  @doc "Pretty-printed JSON: `{overall, counts, findings: rows}`."
  @spec json([map()], map()) :: String.t()
  def json(rows, evaluation) do
    %{
      "overall" => Map.get(evaluation, :overall, "UNEVALUATED"),
      "counts" => Map.get(evaluation, :counts, %{}),
      "findings" => rows
    }
    |> Jason.encode!(pretty: true)
  end

  @doc "RFC 4180 CSV with a header row, formula-safe."
  @spec csv([map()]) :: String.t()
  def csv(rows) do
    header = Enum.map_join(@csv_headers, ",", &csv_cell/1)

    body =
      Enum.map(rows, fn r ->
        @csv_headers
        |> Enum.map(fn h -> r |> Map.get(h) |> csv_value() |> csv_cell() end)
        |> Enum.join(",")
      end)

    Enum.join([header | body], "\n") <> "\n"
  end

  defp csv_value(v) when is_list(v), do: Enum.join(v, "; ")
  defp csv_value(true), do: "true"
  defp csv_value(false), do: "false"
  defp csv_value(nil), do: ""
  defp csv_value(v), do: to_string(v)

  defp csv_cell(value) do
    s = to_string(value)
    s = if String.match?(s, ~r/\A[=+\-@\t\r]/), do: "'" <> s, else: s

    if String.contains?(s, [",", "\"", "\n", "\r"]) do
      "\"" <> String.replace(s, "\"", "\"\"") <> "\""
    else
      s
    end
  end

  @doc "Markdown report: verdict, counts, and a table. Pipes in cells are escaped."
  @spec markdown([map()], map()) :: String.t()
  def markdown(rows, evaluation) do
    counts = Map.get(evaluation, :counts, %{})

    header = """
    # Vulnerability decision report

    **Overall:** #{Map.get(evaluation, :overall, "UNEVALUATED")}

    | BLOCK | REVIEW | ALLOW | Accepted |
    |---|---|---|---|
    | #{counts[:block] || 0} | #{counts[:review] || 0} | #{counts[:allow] || 0} | #{counts[:accepted] || 0} |

    """

    table =
      if rows == [] do
        "No findings.\n"
      else
        cols =
          "| Decision | Severity | CVE | Package | Version | Rule | Reason |\n|---|---|---|---|---|---|---|\n"

        lines =
          Enum.map(rows, fn r ->
            "| #{md(r["decision"])} | #{md(r["severity"])} | #{md(r["cve"] || r["id"])} | #{md(r["package"])} | #{md(r["version"])} | #{md(r["matched_rule"])} | #{md(List.first(r["reasons"]) || "")} |"
          end)

        cols <> Enum.join(lines, "\n") <> "\n"
      end

    header <> table
  end

  defp md(nil), do: ""

  defp md(v) do
    v |> to_string() |> String.replace("|", "\\|") |> String.replace(["\r", "\n"], " ")
  end

  @doc """
  SARIF 2.1.0 log. BLOCK is `error`, REVIEW is `warning`, ALLOW and UNEVALUATED
  are `note`. Accepted risk is `note`, with the exception id in properties.

  Options: `:tool_version` (default `"0.11.0"`), `:artifact` (manifest path for
  the location, default `"package-lock.json"`).
  """
  @spec sarif([map()], keyword()) :: map()
  def sarif(rows, opts \\ []) do
    artifact = Keyword.get(opts, :artifact, "package-lock.json")
    version = Keyword.get(opts, :tool_version, "0.11.0")

    rules =
      rows
      |> Enum.map(&rule_id/1)
      |> Enum.uniq()
      |> Enum.map(fn id ->
        r = Enum.find(rows, &(rule_id(&1) == id))

        %{
          "id" => id,
          "name" => id,
          "shortDescription" => %{"text" => r["summary"] || id}
        }
      end)

    results =
      Enum.map(rows, fn r ->
        %{
          "ruleId" => rule_id(r),
          "level" => level(r),
          "message" => %{"text" => message(r)},
          "locations" => [
            %{"physicalLocation" => %{"artifactLocation" => %{"uri" => artifact}}}
          ],
          "partialFingerprints" => %{"ravnerFindingKey" => r["finding_key"]},
          "properties" => %{
            "decision" => r["decision"],
            "package" => "#{r["package"]}@#{r["version"]}",
            "matchedRule" => r["matched_rule"],
            "acceptedRisk" => r["accepted_risk"],
            "exception" => r["exception"],
            "kev" => r["kev"],
            "epssScore" => r["epss_score"],
            "cvssScore" => r["cvss_score"],
            "fixedVersions" => r["fixed_versions"]
          }
        }
      end)

    %{
      "$schema" => "https://json.schemastore.org/sarif-2.1.0.json",
      "version" => "2.1.0",
      "runs" => [
        %{
          "tool" => %{
            "driver" => %{
              "name" => "Ravner",
              "version" => version,
              "rules" => rules
            }
          },
          "results" => results
        }
      ]
    }
  end

  defp rule_id(r), do: r["cve"] || r["id"]

  defp level(%{"decision" => "BLOCK"}), do: "error"
  defp level(%{"decision" => "REVIEW"}), do: "warning"
  defp level(_), do: "note"

  defp message(r) do
    "#{r["decision"]}: #{rule_id(r)} in #{r["package"]}@#{r["version"]}" <>
      if(r["reasons"] != [], do: " (#{List.first(r["reasons"])})", else: "")
  end

  # CISA's remediation deadline as an ISO date string, nil when not KEV-listed.
  defp kev_due_date(%{kev_entry: %{due_date: due}}) when is_binary(due), do: due
  defp kev_due_date(_), do: nil
end
