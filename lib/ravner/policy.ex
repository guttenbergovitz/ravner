defmodule Ravner.Policy do
  @moduledoc """
  Declarative release gate: ALLOW / REVIEW / BLOCK per vulnerability finding,
  with scoped, owned, time-boxed exceptions and a human-readable `reasons`
  list for every decision (the explain output).

  Port of the decision core of angry-turnip `internal/policy`. Not ported here:
  baseline/delta (ju1.10), evidence states and resolution scope (ju1.16).

  ## Evaluation

    * Rules run in order; the first matching rule decides. No match = ALLOW.
    * An active exception whose scope matches a finding accepts that finding
      (ALLOW, `accepted_risk: true`), unless the finding is more severe than the
      exception's `max_severity`.
    * An expired exception is never applied; the decision comes from the rules
      and the reasons say the exception expired.
    * Overall decision: BLOCK if any finding is BLOCK, else REVIEW if any is
      REVIEW, else ALLOW.

  ## Exception scope

  Every exception must name its scope, so a wildcard cannot happen by accident:
  either `package` with `version` or `all_versions: true`, or `global: true`.
  `owner`, `reason` and `expires_at` (ISO 8601 date) are required. With
  `strict_exceptions: true`, `approval_id` is required too.

  ## Unknown production status

  `production_only` rules need to know whether a dependency is a runtime one.
  When the caller does not supply that (`production:` option), every dependency
  counts as production. That is the stricter reading, not a silent pass.
  """

  alias Ravner.Policy.Evidence
  alias Ravner.Vulns.Finding

  @decisions ~w(ALLOW REVIEW BLOCK)
  @severities ~w(critical high medium low unknown)

  defmodule Rule do
    @moduledoc false
    defstruct [
      :name,
      :decision,
      :min_severity,
      :match_severity,
      :min_cvss,
      :min_epss,
      :known_exploited,
      :description,
      production_only: false,
      new_only: false
    ]
  end

  defmodule Exception do
    @moduledoc false
    defstruct [
      :id,
      :package,
      :version,
      :ecosystem,
      :max_severity,
      :approval_id,
      :owner,
      :reason,
      :expires_at,
      all_versions: false,
      global: false
    ]
  end

  defstruct version: 1,
            strict_exceptions: false,
            rules: [],
            exceptions: [],
            fail_on_scan_error: true,
            fail_on_unsupported: true,
            on_threat_intel_unavailable: nil,
            on_resolution_incomplete: nil

  @type t :: %__MODULE__{}

  # ── Parsing ────────────────────────────────────────────────────────────────

  @doc "Parses and validates a YAML policy. Returns `{:ok, policy}` or `{:error, reason}`."
  @spec parse(String.t()) :: {:ok, t()} | {:error, String.t()}
  def parse(yaml) when is_binary(yaml) do
    with {:ok, doc} <- decode(yaml),
         :ok <- check_version(doc["version"]),
         {:ok, strict?} <- bool(doc, "strict_exceptions", false),
         {:ok, fail_scan} <- bool(doc, "fail_on_scan_error", true),
         {:ok, fail_unsupported} <- bool(doc, "fail_on_unsupported", true),
         {:ok, on_ti} <- optional_decision(doc, "on_threat_intel_unavailable"),
         {:ok, on_res} <- optional_decision(doc, "on_resolution_incomplete"),
         {:ok, rules} <- parse_rules(doc["rules"]),
         {:ok, exceptions} <- parse_exceptions(doc["exceptions"] || [], strict?) do
      {:ok,
       %__MODULE__{
         version: 1,
         strict_exceptions: strict?,
         rules: rules,
         exceptions: exceptions,
         fail_on_scan_error: fail_scan,
         fail_on_unsupported: fail_unsupported,
         on_threat_intel_unavailable: on_ti,
         on_resolution_incomplete: on_res
       }}
    end
  end

  defp decode(yaml) do
    case YamlElixir.read_from_string(yaml) do
      {:ok, doc} when is_map(doc) -> {:ok, doc}
      {:ok, _} -> {:error, "policy must be a mapping"}
      {:error, err} -> {:error, "invalid YAML: #{inspect(err)}"}
    end
  end

  defp check_version(1), do: :ok
  defp check_version(v), do: {:error, "unsupported policy version #{inspect(v)}, expected 1"}

  defp optional_decision(doc, key) do
    case Map.get(doc, key) do
      nil ->
        {:ok, nil}

      v when is_binary(v) ->
        up = v |> String.trim() |> String.upcase()

        if up in @decisions,
          do: {:ok, up},
          else: {:error, "#{key} must be ALLOW, REVIEW or BLOCK, got #{inspect(v)}"}

      other ->
        {:error, "#{key} must be ALLOW, REVIEW or BLOCK, got #{inspect(other)}"}
    end
  end

  defp bool(doc, key, default) do
    case Map.get(doc, key, default) do
      v when is_boolean(v) -> {:ok, v}
      other -> {:error, "#{key} must be true or false, got #{inspect(other)}"}
    end
  end

  defp parse_rules(rules) when is_list(rules) and rules != [] do
    rules
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {raw, idx}, {:ok, acc} ->
      case parse_rule(raw, idx) do
        {:ok, rule} -> {:cont, {:ok, [rule | acc]}}
        {:error, _} = err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      err -> err
    end
  end

  defp parse_rules(_), do: {:error, "policy needs at least one rule"}

  defp parse_rule(raw, idx) when is_map(raw) do
    name = raw["name"] || "rule-#{idx}"
    decision = raw["decision"]

    with :ok <- one_of(decision, @decisions, "rule #{name}: decision"),
         {:ok, min_sev} <- optional_severity(raw, "min_severity", name),
         {:ok, match_sev} <- optional_severity(raw, "match_severity", name),
         {:ok, min_cvss} <- optional_range(raw, "min_cvss", 0.0, 10.0, name),
         {:ok, min_epss} <- optional_range(raw, "min_epss", 0.0, 1.0, name),
         {:ok, kev} <- optional_bool(raw, "known_exploited", name),
         {:ok, prod} <- bool_or_default(raw, "production_only", false, name),
         {:ok, new_only} <- bool_or_default(raw, "new_only", false, name) do
      {:ok,
       %Rule{
         name: name,
         decision: decision,
         min_severity: min_sev,
         match_severity: match_sev,
         min_cvss: min_cvss,
         min_epss: min_epss,
         known_exploited: kev,
         production_only: prod,
         new_only: new_only,
         description: raw["description"]
       }}
    end
  end

  defp parse_rule(_, idx), do: {:error, "rule #{idx} must be a mapping"}

  defp parse_exceptions(list, strict?) when is_list(list) do
    list
    |> Enum.reduce_while({:ok, []}, fn raw, {:ok, acc} ->
      case parse_exception(raw, strict?, acc) do
        {:ok, ex} -> {:cont, {:ok, [ex | acc]}}
        {:error, _} = err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      err -> err
    end
  end

  defp parse_exceptions(_, _), do: {:error, "exceptions must be a list"}

  defp parse_exception(raw, strict?, seen) when is_map(raw) do
    id = raw["id"]

    with :ok <- non_empty(id, "exception id"),
         :ok <- unique_id(id, seen),
         :ok <- non_empty(raw["owner"], "exception #{id}: owner"),
         :ok <- non_empty(raw["reason"], "exception #{id}: reason"),
         {:ok, expires} <- parse_date(raw["expires_at"], id),
         {:ok, max_sev} <- optional_severity(raw, "max_severity", id),
         :ok <- check_scope(raw, id),
         :ok <- check_approval(raw, id, strict?) do
      {:ok,
       %Exception{
         id: id,
         package: raw["package"] && String.downcase(raw["package"]),
         version: raw["version"],
         all_versions: raw["all_versions"] == true,
         global: raw["global"] == true,
         ecosystem: raw["ecosystem"] && String.downcase(raw["ecosystem"]),
         max_severity: max_sev,
         approval_id: raw["approval_id"],
         owner: raw["owner"],
         reason: raw["reason"],
         expires_at: expires
       }}
    end
  end

  defp parse_exception(_, _, _), do: {:error, "exception must be a mapping"}

  defp check_scope(raw, id) do
    package? = is_binary(raw["package"]) and raw["package"] != ""
    version? = is_binary(raw["version"]) and raw["version"] != ""
    all? = raw["all_versions"] == true
    global? = raw["global"] == true

    cond do
      global? and (package? or version? or all?) ->
        {:error, "exception #{id}: global exceptions take no package or version"}

      global? ->
        :ok

      package? and version? and all? ->
        {:error, "exception #{id}: give version or all_versions, not both"}

      package? and (version? or all?) ->
        :ok

      true ->
        {:error,
         "exception #{id}: scope needs package with version or all_versions, or global: true"}
    end
  end

  defp check_approval(raw, id, true) do
    if is_binary(raw["approval_id"]) and raw["approval_id"] != "",
      do: :ok,
      else: {:error, "exception #{id}: strict_exceptions requires approval_id"}
  end

  defp check_approval(_, _, _), do: :ok

  defp unique_id(id, seen) do
    if Enum.any?(seen, &(&1.id == id)),
      do: {:error, "duplicate exception id #{id}"},
      else: :ok
  end

  defp parse_date(value, id) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} ->
        {:ok, date}

      _ ->
        case DateTime.from_iso8601(value) do
          {:ok, dt, _} ->
            {:ok, DateTime.to_date(dt)}

          _ ->
            {:error,
             "exception #{id}: expires_at must be an ISO 8601 date, got #{inspect(value)}"}
        end
    end
  end

  defp parse_date(_, id), do: {:error, "exception #{id}: expires_at is required"}

  defp non_empty(v, _label) when is_binary(v) and v != "", do: :ok
  defp non_empty(_, label), do: {:error, "#{label} is required"}

  defp one_of(v, allowed, label) do
    if v in allowed,
      do: :ok,
      else: {:error, "#{label} must be one of #{Enum.join(allowed, ", ")}"}
  end

  defp optional_severity(raw, key, ctx) do
    case raw[key] do
      nil -> {:ok, nil}
      v when is_binary(v) -> sev_or_error(String.downcase(v), key, ctx)
      v -> {:error, "#{ctx}: #{key} must be a severity, got #{inspect(v)}"}
    end
  end

  defp sev_or_error(v, key, ctx) do
    if v in @severities,
      do: {:ok, v},
      else: {:error, "#{ctx}: #{key} must be one of #{Enum.join(@severities, ", ")}"}
  end

  defp optional_range(raw, key, lo, hi, ctx) do
    case raw[key] do
      nil -> {:ok, nil}
      v when is_number(v) and v >= lo and v <= hi -> {:ok, v * 1.0}
      v -> {:error, "#{ctx}: #{key} must be between #{lo} and #{hi}, got #{inspect(v)}"}
    end
  end

  defp optional_bool(raw, key, ctx) do
    case raw[key] do
      nil -> {:ok, nil}
      v when is_boolean(v) -> {:ok, v}
      v -> {:error, "#{ctx}: #{key} must be true or false, got #{inspect(v)}"}
    end
  end

  defp bool_or_default(raw, key, default, ctx) do
    case raw[key] do
      nil -> {:ok, default}
      v when is_boolean(v) -> {:ok, v}
      v -> {:error, "#{ctx}: #{key} must be true or false, got #{inspect(v)}"}
    end
  end

  # ── Evaluation ─────────────────────────────────────────────────────────────

  @doc """
  Evaluates findings against a policy.

  Options:
    * `:now` - date used for expiry (default today, UTC)
    * `:production` - `MapSet` of `{ecosystem, package, version}` keys that are
      runtime dependencies. Absent = every dependency counts as production.
    * `:new` - `MapSet` of finding keys that are new since the baseline. Absent =
      `new_only` rules never match.

  Returns `%{overall: decision, decisions: [...], counts: %{...}}`. Each decision
  carries `reasons`, the explain text for that finding.
  """
  @spec evaluate([Finding.t()], t(), keyword()) :: map()
  def evaluate(findings, %__MODULE__{} = policy, opts \\ []) do
    now = Keyword.get(opts, :now, Date.utc_today())
    production = Keyword.get(opts, :production)
    new_keys = Keyword.get(opts, :new)
    scan = Keyword.get(opts, :scan)
    needs = needs(policy)

    decisions =
      findings
      |> Enum.map(&decide(&1, policy, now, production, new_keys))
      |> Enum.zip(findings)
      |> Enum.map(fn {d, f} -> threat_fallback(d, f, policy, needs) end)

    {evidence_state, evidence_notes} = Evidence.assess(scan)
    scan_incomplete = scan_incomplete?(scan, policy)

    overall =
      decisions
      |> Enum.map(& &1.decision)
      |> Enum.max_by(&rank_of/1, fn -> "ALLOW" end)
      |> resolution_floor(Keyword.get(opts, :resolution), policy)

    # Incomplete, unverified or invalid evidence overrides ALLOW and exceptions.
    overall =
      if scan_incomplete or evidence_state in [:invalid, :unverified], do: "BLOCK", else: overall

    %{
      overall: overall,
      decisions: decisions,
      evidence_state: evidence_state,
      evidence_notes: evidence_notes,
      scan_incomplete: scan_incomplete,
      counts: %{
        block: Enum.count(decisions, &(&1.decision == "BLOCK")),
        review: Enum.count(decisions, &(&1.decision == "REVIEW")),
        allow: Enum.count(decisions, &(&1.decision == "ALLOW")),
        accepted: Enum.count(decisions, & &1.accepted_risk)
      }
    }
  end

  defp needs(policy) do
    %{
      kev: Enum.any?(policy.rules, &(&1.known_exploited != nil)),
      epss: Enum.any?(policy.rules, &(&1.min_epss != nil))
    }
  end

  # Threat intelligence the rules depend on, but that could not be verified, must not
  # read as a clean ALLOW. An exception that accepted the finding still stands.
  defp threat_fallback(d, f, policy, needs) do
    unverified? =
      (needs.kev and f.kev_status == "unknown") or
        (needs.epss and f.epss_status == "unavailable")

    if unverified? and not d.accepted_risk do
      fallback = policy.on_threat_intel_unavailable || "REVIEW"

      d = %{
        d
        | reasons:
            d.reasons ++
              [
                "threat intelligence unverified (KEV: #{f.kev_status || "n/a"}, EPSS: #{f.epss_status || "n/a"}); a failed lookup is not negative proof"
              ]
      }

      if rank_of(fallback) > rank_of(d.decision),
        do: %{d | decision: fallback, matched_rule: "threat-intel/unavailable"},
        else: d
    else
      d
    end
  end

  defp scan_incomplete?(nil, _policy), do: false

  defp scan_incomplete?(scan, policy) do
    (policy.fail_on_scan_error and Map.get(scan, :failed, 0) > 0) or
      (policy.fail_on_unsupported and Map.get(scan, :unsupported, 0) > 0)
  end

  # Ambiguous or unresolved dependency edges: raise to on_resolution_incomplete, or REVIEW.
  defp resolution_floor(overall, nil, _policy), do: overall

  defp resolution_floor(overall, %{defects: true}, policy) do
    floor = policy.on_resolution_incomplete || "REVIEW"
    if rank_of(floor) > rank_of(overall), do: floor, else: overall
  end

  defp resolution_floor(overall, _, _policy), do: overall

  defp rank_of("BLOCK"), do: 2
  defp rank_of("REVIEW"), do: 1
  defp rank_of(_), do: 0

  defp decide(f, policy, now, production, new_keys) do
    key = finding_key(f)
    sev = severity(f)

    {active, expired} =
      policy.exceptions
      |> Enum.filter(&exception_matches?(&1, f))
      |> Enum.split_with(&(Date.compare(&1.expires_at, now) != :lt))

    expired_notes =
      Enum.map(expired, &"exception #{&1.id} expired on #{&1.expires_at}; not applied")

    case active do
      [ex | _] ->
        if covers?(ex, sev) do
          accepted(ex, key, expired_notes)
        else
          rule_decision(
            f,
            sev,
            key,
            policy,
            production,
            new_keys,
            expired_notes ++
              ["exception #{ex.id} does not cover #{sev} severity (max #{ex.max_severity})"]
          )
        end

      [] ->
        rule_decision(f, sev, key, policy, production, new_keys, expired_notes)
    end
  end

  defp covers?(%Exception{max_severity: nil}, _sev), do: true
  defp covers?(%Exception{max_severity: max}, sev), do: rank(sev) <= rank(max)

  defp accepted(ex, key, expired_notes) do
    %{
      finding: key,
      decision: "ALLOW",
      matched_rule: nil,
      accepted_risk: true,
      exception: ex.id,
      reasons:
        [
          "accepted by exception #{ex.id} (owner #{ex.owner}, expires #{ex.expires_at}): #{ex.reason}"
        ] ++ expired_notes
    }
  end

  defp rule_decision(f, sev, key, policy, production, new_keys, notes) do
    case Enum.find(policy.rules, &rule_matches?(&1, f, production, new_keys)) do
      nil ->
        %{
          finding: key,
          decision: "ALLOW",
          matched_rule: nil,
          accepted_risk: false,
          exception: nil,
          reasons: ["no rule matched; allowed"] ++ notes
        }

      rule ->
        %{
          finding: key,
          decision: rule.decision,
          matched_rule: rule.name,
          accepted_risk: false,
          exception: nil,
          reasons:
            ["rule #{rule.name}: #{rule.description || "#{sev} severity"} -> #{rule.decision}"] ++
              notes
        }
    end
  end

  defp rule_matches?(rule, f, production, new_keys) do
    sev = severity(f)

    checks = [
      is_nil(rule.min_severity) or rank(sev) >= rank(rule.min_severity),
      is_nil(rule.match_severity) or sev == rule.match_severity,
      is_nil(rule.min_cvss) or (is_number(f.cvss_score) and f.cvss_score >= rule.min_cvss),
      is_nil(rule.min_epss) or (is_number(f.epss_score) and f.epss_score >= rule.min_epss),
      is_nil(rule.known_exploited) or kev_listed?(f) == rule.known_exploited,
      not rule.production_only or production?(f, production),
      not rule.new_only or member?(new_keys, finding_key(f))
    ]

    Enum.all?(checks)
  end

  defp exception_matches?(ex, f) do
    eco_ok = is_nil(ex.ecosystem) or String.downcase(to_string(f.ecosystem)) == ex.ecosystem

    scope_ok =
      ex.global or
        (String.downcase(to_string(f.package)) == ex.package and
           (ex.all_versions or f.version == ex.version))

    eco_ok and scope_ok
  end

  defp production?(_f, nil), do: true

  defp production?(f, %MapSet{} = set),
    do: MapSet.member?(set, {f.ecosystem, f.package, f.version})

  defp member?(%MapSet{} = set, key), do: MapSet.member?(set, key)
  defp member?(_, _), do: false

  defp kev_listed?(%Finding{kev_status: "listed"}), do: true
  defp kev_listed?(_), do: false

  defp severity(%Finding{severity: s}) when is_binary(s) and s != "", do: String.downcase(s)
  defp severity(_), do: "unknown"

  defp rank(sev),
    do:
      Map.fetch!(%{"unknown" => 0, "low" => 1, "medium" => 2, "high" => 3, "critical" => 4}, sev)

  @doc "Stable key for a finding; used by `:new` in `evaluate/3` and by `Ravner.Policy.Baseline`."
  @spec finding_key(Finding.t()) :: String.t()
  def finding_key(f), do: "#{f.ecosystem}:#{f.package}@#{f.version}:#{f.cve || f.id}"
end
