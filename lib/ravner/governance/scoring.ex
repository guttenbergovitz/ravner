defmodule Ravner.Governance.Scoring do
  @moduledoc """
  Unified posture score. One weight table for every source: a domain scan
  without a repository and a repository scan with a domain both call this
  module, so the same element costs the same points. The sources differ only in
  how many dimensions they can measure.

  ## Dimensions

  `vulnerabilities`, `secrets`, `ssl`, `headers`, `uptime`, `ports`. Each one
  is either measured (a value, possibly empty) or `:unmeasured`.

  An unmeasured dimension deducts nothing and is reported in `unmeasured`. It
  is never treated as clean. A dimension with a measured value that is
  harmless (e.g. no CVEs found by a scan that ran) deducts 0 and counts as
  measured.

  ## Weights

    * Vulnerability (per distinct CVE): severity base points (critical 25,
      high 10, medium 3, low 1), times exposure (direct 1.0, transitive 0.5),
      plus 10 when CISA KEV lists it as actively exploited, plus 5 when EPSS
      is at least 0.5.
    * Active leaked secret: 20 each.
    * SSL: expired 30; 14 days or fewer 15; 30 days or fewer 5.
    * Missing security header (HSTS, CSP, clickjacking protection): 5 each.
    * Uptime: down 15; 30-day availability below 95% 10; below 99.9% 5.
    * Risky exposed port: 5 each, capped at 15.

  Vulnerabilities are deduplicated by key (CVE id) before weighting, so a CVE
  reported by both a repository and a domain counts once. Callers pass the
  richer source first (repository rows carry KEV/EPSS), and the first occurrence
  wins.

  ## Coverage and grade

  `coverage` is the share of the six dimensions that were measured. Below the
  threshold (`config :ravner, :risk_coverage_threshold`, default 0.8) the score
  is still shown, flagged `incomplete?: true`, and the letter grade is capped at
  B, because a high number built on missing dimensions must not read as an A.
  """

  @dimensions [:vulnerabilities, :secrets, :ssl, :headers, :uptime, :ports]

  @severity_points %{"critical" => 25, "high" => 10, "medium" => 3, "low" => 1}
  @kev_bonus 10
  @epss_threshold 0.5
  @epss_bonus 5
  @secret_points 20
  @header_points 5
  @risky_ports [
    {21, "FTP (21)"},
    {22, "SSH (22)"},
    {23, "Telnet (23)"},
    {3306, "MySQL (3306)"},
    {5432, "PostgreSQL (5432)"},
    {6379, "Redis (6379)"},
    {27_017, "MongoDB (27017)"}
  ]

  @type vuln :: %{
          required(:key) => String.t(),
          required(:severity) => String.t() | nil,
          optional(:kev?) => boolean(),
          optional(:epss) => float() | nil,
          optional(:direct) => boolean() | nil
        }

  @type input :: %{
          optional(:vulnerabilities) => [vuln()] | :unmeasured,
          optional(:secrets) => non_neg_integer() | :unmeasured,
          optional(:ssl) => %{days: integer() | nil, expired?: boolean()} | :unmeasured,
          optional(:headers) => map() | :unmeasured,
          optional(:uptime) => %{up: boolean() | nil, ratio: float() | nil} | :unmeasured,
          optional(:ports) => [integer()] | :unmeasured
        }

  defp normalize_status(nil), do: :unmeasured
  defp normalize_status(value), do: value

  @doc "The six dimensions, in report order."
  def dimensions, do: @dimensions

  @doc "Scores an input map. Missing keys count as `:unmeasured`."
  @spec score(input()) :: map()
  def score(input) do
    # nil is an absent reading, same as a missing key. It must not score as measured-clean.
    status = Map.new(@dimensions, fn d -> {d, normalize_status(Map.get(input, d))} end)

    # Measured dimensions only: an unmeasured one has no entry and deducts nothing.
    points =
      for {d, v} <- status, v != :unmeasured, into: %{}, do: {d, dimension_points(d, v)}

    deductions = Map.new(@dimensions, fn d -> {d, Map.get(points, d, 0)} end)

    drivers =
      vulnerability_drivers(status[:vulnerabilities]) ++
        Enum.flat_map(@dimensions -- [:vulnerabilities], &drivers_for(&1, deductions))

    measured = for {d, v} <- status, v != :unmeasured, do: d
    unmeasured = for {d, v} <- status, v == :unmeasured, do: d
    coverage = length(measured) / length(@dimensions)
    threshold = threshold()
    incomplete? = coverage < threshold

    total = deductions |> Map.values() |> Enum.sum()
    score = clamp(100 - total)
    grade = if incomplete?, do: cap_grade(letter(score)), else: letter(score)

    drivers =
      if incomplete? do
        drivers ++
          [
            "Incomplete data: #{percent(coverage)}% of dimensions measured (threshold #{percent(threshold)}%); not measured: #{Enum.map_join(unmeasured, ", ", &to_string/1)}"
          ]
      else
        drivers
      end

    %{
      score: score,
      grade: grade,
      coverage: Float.round(coverage, 4),
      threshold: threshold,
      incomplete?: incomplete?,
      measured: measured,
      unmeasured: unmeasured,
      deductions: deductions,
      drivers: drivers
    }
  end

  @doc "Severity base points for a severity label (unknown labels count as medium)."
  def severity_points(severity),
    do: Map.get(@severity_points, severity, @severity_points["medium"])

  @doc "Points for one distinct vulnerability."
  @spec vulnerability_points(vuln()) :: integer()
  def vulnerability_points(v) do
    exposure = if Map.get(v, :direct) == false, do: 0.5, else: 1.0
    base = severity_points(v[:severity]) * exposure
    kev = if Map.get(v, :kev?) == true, do: @kev_bonus, else: 0
    epss = if is_number(Map.get(v, :epss)) and v.epss >= @epss_threshold, do: @epss_bonus, else: 0
    round(base) + kev + epss
  end

  @doc "Deduplicates vulnerabilities by key, keeping the first occurrence."
  @spec dedupe([vuln()]) :: [vuln()]
  def dedupe(vulns), do: Enum.uniq_by(vulns, & &1.key)

  @doc "Letter grade for a 0-100 score (A+ .. F)."
  def letter(score) when score >= 95, do: "A+"
  def letter(score) when score >= 90, do: "A"
  def letter(score) when score >= 80, do: "B"
  def letter(score) when score >= 65, do: "C"
  def letter(score) when score >= 50, do: "D"
  def letter(_), do: "F"

  @doc "Configured coverage threshold (default 0.8)."
  def threshold, do: Application.get_env(:ravner, :risk_coverage_threshold, 0.8)

  # ── Dimension points ───────────────────────────────────────────────────────

  defp dimension_points(:vulnerabilities, vulns) do
    vulns |> dedupe() |> Enum.map(&vulnerability_points/1) |> Enum.sum()
  end

  defp dimension_points(:secrets, count) when is_integer(count), do: count * @secret_points

  defp dimension_points(:ssl, %{expired?: true}), do: 30
  defp dimension_points(:ssl, %{days: d}) when is_integer(d) and d < 0, do: 30
  defp dimension_points(:ssl, %{days: d}) when is_integer(d) and d <= 14, do: 15
  defp dimension_points(:ssl, %{days: d}) when is_integer(d) and d <= 30, do: 5
  defp dimension_points(:ssl, _), do: 0

  defp dimension_points(:headers, headers) when is_map(headers) do
    h = Map.new(headers, fn {k, v} -> {k |> to_string() |> String.downcase(), v} end)
    csp = to_string(h["content-security-policy"] || "")

    # The probe stores `nil` for absent headers: presence means a non-blank value.
    present? = fn key -> to_string(h[key] || "") != "" end

    missing =
      [
        not present?.("strict-transport-security"),
        not present?.("content-security-policy"),
        not (present?.("x-frame-options") or String.contains?(csp, "frame-ancestors"))
      ]

    Enum.count(missing, & &1) * @header_points
  end

  defp dimension_points(:uptime, %{up: false} = u), do: 15 + ratio_points(u[:ratio])
  defp dimension_points(:uptime, u), do: ratio_points(u[:ratio])

  defp dimension_points(:ports, ports) when is_list(ports) do
    exposed = Enum.count(@risky_ports, fn {p, _} -> p in ports end)
    min(exposed * 5, 15)
  end

  defp dimension_points(_, _), do: 0

  defp ratio_points(r) when is_number(r) and r < 0.95, do: 10
  defp ratio_points(r) when is_number(r) and r < 0.999, do: 5
  defp ratio_points(_), do: 0

  # ── Drivers (human-readable reasons) ───────────────────────────────────────

  defp vulnerability_drivers(vulns) when is_list(vulns) do
    distinct = dedupe(vulns)

    for {severity, label} <- [
          {"critical", "Critical CVE / vulnerability finding(s)"},
          {"high", "High-severity CVE / vulnerability finding(s)"},
          {"medium", "Medium-severity CVE / vulnerability finding(s)"}
        ],
        n = Enum.count(distinct, &(&1.severity == severity)),
        n > 0 do
      pts = Enum.sum(for v <- distinct, v.severity == severity, do: vulnerability_points(v))
      "#{n} #{label} detected (-#{pts} pts)"
    end
  end

  defp vulnerability_drivers(_), do: []

  defp drivers_for(:secrets, d),
    do: driver(d, :secrets, "Active hardcoded secret/credential leak(s) in repository")

  defp drivers_for(:ssl, d), do: driver(d, :ssl, "SSL/TLS certificate")
  defp drivers_for(:headers, d), do: driver(d, :headers, "Missing security headers")
  defp drivers_for(:uptime, d), do: driver(d, :uptime, "Uptime / availability")
  defp drivers_for(:ports, d), do: driver(d, :ports, "Exposed sensitive/administrative port(s)")

  defp driver(deductions, key, label) do
    case Map.get(deductions, key, 0) do
      0 -> []
      p -> ["#{label} (-#{p} pts)"]
    end
  end

  # ── Helpers ────────────────────────────────────────────────────────────────

  defp clamp(n), do: n |> max(0) |> min(100)

  @grade_order ["A+", "A", "B", "C", "D", "F"]

  # Never better than B on incomplete data.
  defp cap_grade(grade) do
    if Enum.find_index(@grade_order, &(&1 == grade)) < Enum.find_index(@grade_order, &(&1 == "B")),
      do: "B",
      else: grade
  end

  defp percent(x), do: round(x * 100)
end
