defmodule Ravner.Governance.ComplianceEvaluator do
  @moduledoc """
  Technical checks Ravner can run from its scans and inventory, each tagged with the
  ISO 27001:2022, NIS2 (EU 2022/2555) and DORA requirements it relates to.

  These are pieces of evidence, not a compliance verdict: every check carries what it
  does not show (`:limit`), and `not_checked/0` lists what Ravner does not see at all.
  There is deliberately no overall percentage.
  """

  alias Ravner.{Accounts, DeliverySettings, Domains, Inventory, SecurityScans, Uptime}
  alias Ravner.Domains.DriftDetector
  alias Ravner.Accounts.SsoPolicy
  alias Ravner.Governance.{ComplianceScope, RepositoryEvidence, RiskExceptions, RiskSnapshots}
  alias Ravner.Notifications.Rules

  # :not_assessed means no scan data exists yet. It is never a pass and scores 0.
  @type status :: :pass | :partial | :fail | :not_assessed

  @type control :: %{
          id: String.t(),
          pillar: String.t(),
          title: String.t(),
          frameworks: %{
            iso27001: String.t() | nil,
            nis2: String.t() | nil,
            dora: String.t() | nil
          },
          status: status(),
          evidence: String.t(),
          remediate_label: String.t(),
          remediate_href: String.t()
        }

  @type evaluation :: %{
          evaluated_at: DateTime.t(),
          framework: String.t(),
          passing_count: non_neg_integer(),
          partial_count: non_neg_integer(),
          failing_count: non_neg_integer(),
          not_assessed_count: non_neg_integer(),
          out_of_scope: boolean(),
          risk_exceptions: %{
            active: non_neg_integer(),
            expired: non_neg_integer(),
            expiring_30_days: non_neg_integer(),
            revoked: non_neg_integer(),
            total: non_neg_integer(),
            without_approver: non_neg_integer()
          },
          scope: map(),
          controls: [control()]
        }

  @doc """
  Evaluates all 12 live controls and optionally filters by framework
  (`"all"`, `"iso27001"`, `"nis2"`, or `"dora"`).

  Controls are limited to frameworks the organization is in scope for (see
  `Ravner.Governance.ComplianceScope`). When the requested framework is explicitly
  out of scope, `controls` is empty and `out_of_scope` is `true`.
  """
  @spec evaluate(String.t()) :: evaluation()
  def evaluate(framework \\ "all") do
    scope = ComplianceScope.get()

    in_scope =
      for fw <- ComplianceScope.frameworks(), ComplianceScope.in_scope?(scope[fw]), do: fw

    out_of_scope =
      framework in ComplianceScope.frameworks() and framework not in in_scope

    controls =
      if out_of_scope do
        []
      else
        build_all_controls()
        |> filter_by_scope(in_scope)
        |> filter_by_framework(framework)
      end

    eval = summarize(controls, framework)

    Map.merge(eval, %{
      scope: scope,
      out_of_scope: out_of_scope,
      risk_exceptions: risk_exception_summary()
    })
  end

  # What each check does not tell you, keyed by control id.
  @limits %{
    "asset_inventory" => "Only what was entered or discovered. Assets nobody added are missing.",
    "mail_spoofing" =>
      "DNS records of apex domains only. Not DKIM, and not how your mail server treats incoming mail.",
    "disclosure_channel" =>
      "That a contact is published, not that reports are handled. A blocked request looks like a missing file.",
    "critical_app_owners" => "That an owner is recorded, not that they act on it.",
    "ssl_hygiene" =>
      "Certificates of primary domains only. Not encryption of stored data or internal traffic.",
    "vulnerability_management" =>
      "Only what scans can see. No finding does not mean no vulnerability, and time to fix is not recorded.",
    "secret_leakage" => "Tracked repositories only, and only patterns the scanner knows.",
    "sbom_coverage" => "A list of dependencies, not an assessment of suppliers.",
    "kev_remediation" => "Repository dependencies only.",
    "license_compliance" => "Licence detection, not a legal review.",
    "iac_hygiene" => "Configuration files in repositories, not what is deployed.",
    "uptime_availability" =>
      "Whether endpoints answer. Not a continuity plan, backups or a restore test.",
    "alert_routing" =>
      "That alerts are configured. Not an incident process, its records or reporting deadlines.",
    "supply_chain_docs" => "That documentation is marked as present. Its content is not read.",
    "oidc_sso" =>
      "Sign-in to Ravner only. Not your other systems, and not whether the provider requires MFA.",
    "rbac_directory_sync" => "Accounts in Ravner only.",
    "risk_exception_hygiene" => "Exceptions recorded in Ravner, not a risk analysis.",
    "drift_and_trends" => "Changes visible from outside, not system logs or change management."
  }

  @not_checked [
    "Internal network, servers and workstations",
    "Access rights and multi-factor authentication in your systems",
    "Backups and restore tests",
    "Logging, monitoring and attack detection",
    "Incident handling and reporting to authorities",
    "Policies, risk analysis and management decisions",
    "Staff training",
    "Supplier assessment and contracts"
  ]

  @doc "Areas these frameworks require that Ravner does not check at all."
  @spec not_checked() :: [String.t()]
  def not_checked, do: @not_checked

  @doc "Wording for a check status. A clean check is not a met requirement."
  @spec status_label(atom()) :: String.t()
  def status_label(:pass), do: "No issues found"
  def status_label(:partial), do: "Attention"
  def status_label(:fail), do: "Problem"
  def status_label(:not_assessed), do: "Not checked"

  @doc """
  Serializes an evaluation into an auditor-ready Markdown Audit Evidence Pack.
  """
  @spec to_markdown(evaluation()) :: String.t()
  def to_markdown(eval) do
    ts = Calendar.strftime(eval.evaluated_at, "%Y-%m-%d %H:%M UTC")
    fw_label = framework_label(eval.framework)

    rows =
      Enum.map_join(eval.controls, "\n", fn c ->
        badge = status_label(c.status)
        clauses = format_clauses(c.frameworks)
        "| #{badge} | **#{c.title}** | #{clauses} | #{c.evidence} | #{c.limit} |"
      end)

    scope_rows =
      Enum.map_join(ComplianceScope.frameworks(), "\n", fn fw ->
        entry = eval.scope[fw]
        basis = ComplianceScope.basis_label(fw, entry.basis) || "not recorded"
        note = if entry.note, do: " Note: #{entry.note}", else: ""
        "- **#{framework_label(fw)}**: #{scope_status(entry)} (basis: #{basis}).#{note}"
      end)

    """
    # Ravner Technical Evidence (#{fw_label})
    Generated: #{ts}

    This is technical evidence from scans and the inventory. It does not state whether the
    organization complies with any framework.

    ## Summary
    - **No issues found**: #{eval.passing_count}
    - **Attention**: #{eval.partial_count}
    - **Problem**: #{eval.failing_count}
    - **Not checked**: #{eval.not_assessed_count}

    ## Regulatory Scope
    #{scope_rows}

    ## Risk Exceptions
    #{exception_block(eval[:risk_exceptions])}

    ## Checks

    | Result | Check | Related requirements | What was found | What this does not show |
    |---|---|---|---|---|
    #{rows}

    ## Not checked by Ravner
    #{Enum.map_join(@not_checked, "\n", &"- #{&1}")}
    """
  end

  # ── Control Evaluators ──────────────────────────────────────────────────────

  defp build_all_controls do
    stats = Domains.dashboard_stats()
    sec = SecurityScans.portfolio_security_summary()
    triage = Inventory.triage_summary()
    repo_stats = Inventory.repository_stats()
    orphan = Inventory.orphan_repository_vulnerability_counts()
    apps = Inventory.list_applications()
    monitors = Uptime.list_monitored_domains()
    oidc = DeliverySettings.oidc_status()
    chatops = DeliverySettings.chatops_status()
    users = Accounts.list_users(preload: [:person])
    drift_events = DriftDetector.list_unacknowledged(50)
    snapshots = RiskSnapshots.list_recent_snapshots(14)
    repo_evidence = RepositoryEvidence.summary()

    external = SecurityScans.external_check_results()

    _ = RiskExceptions.expire_overdue_exceptions()
    all_exceptions = RiskExceptions.list_risk_exceptions()

    [
      eval_inventory_classification(triage, any_assets?(apps, repo_stats)),
      eval_critical_app_owners(apps),
      eval_ssl_hygiene(stats.ssl),
      eval_mail_spoofing(external),
      eval_disclosure_channel(external),
      eval_vulnerability_remediation(sec, repo_stats, orphan),
      eval_secret_leakage(repo_stats),
      eval_sbom_coverage(repo_evidence),
      eval_kev_remediation(repo_evidence),
      eval_license_compliance(repo_evidence),
      eval_iac_hygiene(repo_evidence),
      eval_uptime_availability(monitors),
      eval_alert_routing(chatops),
      eval_agency_and_critical_docs(apps),
      eval_oidc_sso(oidc, SsoPolicy.enforced_for_all?()),
      eval_scoped_directory_sync(users),
      eval_risk_exceptions(all_exceptions),
      eval_drift_and_trends(drift_events, snapshots)
    ]
    |> Enum.map(&Map.put(&1, :limit, Map.fetch!(@limits, &1.id)))
  end

  defp any_assets?(apps, repo_stats) do
    apps != [] or repo_stats.total > 0 or Ravner.Repo.exists?(Ravner.Domains.Domain)
  end

  defp eval_inventory_classification(triage, any_assets?) do
    status =
      cond do
        triage.total > 10 -> :fail
        triage.total > 0 -> :partial
        any_assets? -> :pass
        true -> :not_assessed
      end

    %{
      id: "asset_inventory",
      pillar: "Inventory & Ownership",
      title: "Asset Classification & Ownership Coverage",
      frameworks: %{
        iso27001: "A.5.9, A.5.10",
        nis2: "Art. 21(2)(a), (i)",
        dora: "Art. 8"
      },
      status: status,
      evidence:
        "#{triage.total} unclassified asset(s) (#{triage.unassigned_domains} domains, #{triage.unclassified_applications} apps, #{triage.unassigned_repositories} repos).",
      remediate_label: "Open Asset Triage",
      remediate_href: "/admin/triage"
    }
  end

  defp eval_critical_app_owners(apps) do
    critical = Enum.filter(apps, &(&1.criticality in ["mission_critical", "tier_1"]))
    missing_apps = Enum.filter(critical, &is_nil(&1.technical_owner_id))
    missing = length(missing_apps)
    total = length(critical)

    status =
      cond do
        total == 0 -> :not_assessed
        missing == 0 -> :pass
        missing < total -> :partial
        true -> :fail
      end

    items =
      missing_apps
      |> Enum.take(10)
      |> Enum.map(fn app ->
        %{
          label: app.name,
          detail: "#{app.criticality} · Missing Technical Owner",
          href: "/ownership/applications/#{app.id}/edit",
          accept_risk_href:
            "/admin/risk-exceptions?target_type=application&target_id=#{app.id}&finding_ref=missing_technical_owner&title=#{URI.encode_www_form("Missing Technical Owner: #{app.name}")}"
        }
      end)

    %{
      id: "critical_app_owners",
      pillar: "Inventory & Ownership",
      title: "Critical Application Technical Ownership",
      frameworks: %{
        iso27001: "A.5.9, A.5.2",
        nis2: "Art. 21(2)(a), (i)",
        dora: "Art. 8(4)"
      },
      status: status,
      evidence:
        "#{total - missing}/#{total} Mission Critical / Tier 1 app(s) have a Technical Owner.",
      items: items,
      remediate_label: "Review Landscape",
      remediate_href: "/ownership/landscape"
    }
  end

  defp eval_ssl_hygiene(ssl) do
    expired = ssl.expired || 0
    soon_14d = Map.get(ssl, :soon_14d, 0) || 0

    status =
      cond do
        expired > 0 -> :fail
        soon_14d > 0 -> :partial
        (ssl.total || 0) == 0 -> :not_assessed
        true -> :pass
      end

    %{
      id: "ssl_hygiene",
      pillar: "Cryptography & Transport",
      title: "Primary SSL / TLS Certificate Hygiene",
      frameworks: %{
        iso27001: "A.8.24",
        nis2: "Art. 21(2)(h)",
        dora: "Art. 9(3)"
      },
      status: status,
      evidence:
        "#{expired} expired and #{soon_14d} expiring <= 14d across #{ssl.total || 0} Primary operational domain(s).",
      remediate_label: "Triage SSL",
      remediate_href: "/admin/certificates?status=attention"
    }
  end

  defp eval_mail_spoofing(results) do
    checked = Enum.filter(results, & &1.mail_checked?)
    affected = Enum.filter(checked, &(&1.mail != []))
    serious? = Enum.any?(affected, fn r -> Enum.any?(r.mail, &(&1.severity != "low")) end)

    %{
      id: "mail_spoofing",
      pillar: "Cryptography & Transport",
      title: "Protection Against E-mail Spoofing (SPF, DMARC)",
      frameworks: %{iso27001: "A.5.14", nis2: "Art. 21(2)(g)", dora: nil},
      status: external_status(results, checked, affected, serious?),
      evidence:
        "#{length(affected)} of #{length(checked)} checked apex domain(s) with SPF or DMARC issues; " <>
          "#{length(results) - length(checked)} not checked.",
      items: external_items(affected, &Enum.map_join(&1.mail, ", ", fn f -> f.title end)),
      remediate_label: "Inspect Domains",
      remediate_href: "/dashboard"
    }
  end

  defp eval_disclosure_channel(results) do
    checked = Enum.filter(results, & &1.disclosure_checked?)
    affected = Enum.filter(checked, & &1.disclosure_missing?)

    %{
      id: "disclosure_channel",
      pillar: "Vulnerability Management",
      title: "Vulnerability Disclosure Contact (security.txt)",
      frameworks: %{iso27001: "A.8.8", nis2: "Art. 21(2)(e)", dora: nil},
      status: external_status(results, checked, affected, false),
      evidence:
        "#{length(affected)} of #{length(checked)} checked apex domain(s) publish no security.txt; " <>
          "#{length(results) - length(checked)} not checked.",
      items: external_items(affected, fn _ -> "No security.txt" end),
      remediate_label: "Inspect Domains",
      remediate_href: "/dashboard"
    }
  end

  defp external_status(_results, [], _affected, _serious?), do: :not_assessed
  defp external_status(_results, _checked, _affected, true), do: :fail

  defp external_status(results, checked, affected, false) do
    if affected == [] and length(checked) == length(results), do: :pass, else: :partial
  end

  defp external_items(affected, detail) do
    affected
    |> Enum.take(10)
    |> Enum.map(
      &%{
        label: &1.name,
        detail: detail.(&1),
        href: "/domains/#{&1.id}/security",
        accept_risk_href: nil
      }
    )
  end

  defp eval_vulnerability_remediation(sec, repo_stats, orphan) do
    # sec already covers repository findings of every domain (canonical set); adding
    # repo_stats would count the same CVEs twice. Orphan repos are in no domain, so
    # they are added from their own count, which sec cannot contain.
    crit = sec.critical + orphan.critical
    high = sec.high + orphan.high

    domains_missing = max(sec.domains_total - sec.scanned_domains_count, 0)
    repos_missing = max(repo_stats.total - repo_stats.scanned, 0)
    full_coverage? = domains_missing == 0 and repos_missing == 0

    status =
      cond do
        # A known critical or high finding is evidence, whatever the coverage says.
        crit > 0 -> :fail
        high > 0 -> :partial
        sec.scanned_domains_count == 0 and repo_stats.scanned == 0 -> :not_assessed
        not full_coverage? -> :partial
        true -> :pass
      end

    %{
      id: "vulnerability_management",
      pillar: "Vulnerability Management",
      title: "Critical & High Vulnerability Remediation",
      frameworks: %{
        iso27001: "A.8.8",
        nis2: "Art. 21(2)(e)",
        dora: "Art. 9"
      },
      status: status,
      evidence:
        cond do
          status == :not_assessed ->
            "No vulnerability scan has run on any domain or repository yet."

          crit > 0 or high > 0 ->
            "#{crit} critical and #{high} high open findings across domains and repositories."

          true ->
            "Coverage: #{sec.scanned_domains_count} of #{sec.domains_total} domain(s) and " <>
              "#{repo_stats.scanned} of #{repo_stats.total} repository(ies) scanned."
        end,
      remediate_label: "Inspect Security",
      remediate_href: "/dashboard"
    }
  end

  defp eval_secret_leakage(repo_stats) do
    secrets = repo_stats.secrets_count

    %{
      id: "secret_leakage",
      pillar: "Vulnerability Management",
      title: "Zero Active Hardcoded Secrets in Repositories",
      frameworks: %{
        iso27001: "A.8.24, A.8.28",
        nis2: "Art. 21(2)(e), (i)",
        dora: "Art. 9(4)"
      },
      status:
        cond do
          repo_stats.secrets_scanned == 0 -> :not_assessed
          secrets > 0 -> :fail
          repo_stats.secrets_complete < repo_stats.total -> :partial
          true -> :pass
        end,
      evidence:
        cond do
          repo_stats.secrets_scanned == 0 ->
            "No repository has been secret-scanned yet (#{repo_stats.total} tracked)."

          secrets > 0 ->
            "#{secrets} active secret(s) detected across #{repo_stats.total} tracked repo(s)."

          true ->
            "No active secrets found. Complete secret scans: #{repo_stats.secrets_complete} of " <>
              "#{repo_stats.total} repo(s)#{partial_note(repo_stats)}."
        end,
      remediate_label: "Review Repos",
      remediate_href: "/admin/repositories"
    }
  end

  defp partial_note(%{secrets_scanned: scanned, secrets_complete: complete})
       when scanned > complete,
       do: "; #{scanned - complete} scanned only in part"

  defp partial_note(_), do: ""

  # Partial evidence is never a pass: a repository whose last scan was partial or
  # unverified, or that was never scanned, keeps the control below pass.
  @doc false
  def sbom_coverage_status(ev) do
    cond do
      ev.complete == ev.total -> :pass
      ev.complete == 0 -> :fail
      true -> :partial
    end
  end

  # Overdue KEV finding is a fail. A KEV finding still inside its deadline is only
  # partial: it is open, but CISA's window has not closed.
  @doc false
  def kev_remediation_status(ev) do
    cond do
      Map.get(ev, :kev_overdue, 0) > 0 -> :fail
      ev.kev_listed_open > 0 -> :partial
      ev.kev_unknown_open > 0 -> :partial
      ev.total > 0 and ev.never_scanned == ev.total -> :partial
      true -> :pass
    end
  end

  defp eval_sbom_coverage(%{total: 0}) do
    %{
      id: "sbom_coverage",
      pillar: "Supply Chain",
      title: "Software Bill of Materials Coverage",
      frameworks: %{iso27001: "A.5.21", nis2: "Art. 21(2)(d)", dora: "Art. 28"},
      status: :fail,
      evidence: "No repositories tracked, so no dependency inventory exists.",
      remediate_label: "Add Repositories",
      remediate_href: "/admin/repositories"
    }
  end

  defp eval_sbom_coverage(ev) do
    status = sbom_coverage_status(ev)

    %{
      id: "sbom_coverage",
      pillar: "Supply Chain",
      title: "Software Bill of Materials Coverage",
      frameworks: %{iso27001: "A.5.21", nis2: "Art. 21(2)(d)", dora: "Art. 28"},
      status: status,
      evidence:
        "#{ev.complete}/#{ev.total} repo(s) with complete dependency evidence; " <>
          "#{ev.partial} partial, #{ev.unverified} unverified, #{ev.never_scanned} never scanned.",
      remediate_label: "Review Repos",
      remediate_href: "/admin/repositories"
    }
  end

  # Known-exploited findings still open are a fail. An unverified KEV status is only
  # partial: the catalogue could not be checked, which is not the same as not listed.
  defp eval_kev_remediation(ev) do
    status = kev_remediation_status(ev)

    %{
      id: "kev_remediation",
      pillar: "Vulnerability Management",
      title: "Known Exploited Vulnerabilities Remediated",
      frameworks: %{iso27001: "A.8.8", nis2: "Art. 21(2)(e)", dora: "Art. 9"},
      status: status,
      evidence:
        "#{ev.kev_listed_open} open KEV-listed finding(s), #{ev.kev_overdue} past CISA's deadline; " <>
          "#{ev.kev_unknown_open} with unverified KEV status.",
      remediate_label: "Review Repos",
      remediate_href: "/admin/repositories"
    }
  end

  @doc false
  def license_compliance_status(ev) do
    cond do
      ev.total == 0 -> :fail
      ev.licence_checked == 0 -> :fail
      ev.licence_checked < ev.total or ev.licence_copyleft > 0 -> :partial
      true -> :pass
    end
  end

  @doc false
  def iac_hygiene_status(ev) do
    cond do
      ev.total == 0 -> :fail
      ev.iac_high > 0 -> :fail
      ev.iac_checked < ev.total -> :partial
      true -> :pass
    end
  end

  # Copyleft is not a breach by itself: it needs a licence review, so it is partial.
  defp eval_license_compliance(ev) do
    %{
      id: "license_compliance",
      pillar: "Supply Chain",
      title: "Open Source Licence Compliance",
      frameworks: %{iso27001: "A.5.32", nis2: "Art. 21(2)(d)", dora: "Art. 28"},
      status: license_compliance_status(ev),
      evidence:
        "#{ev.licence_checked}/#{ev.total} repo(s) with complete licence evidence; " <>
          "#{ev.licence_copyleft} copyleft licence(s) awaiting review.",
      remediate_label: "Review Repos",
      remediate_href: "/admin/repositories"
    }
  end

  # IaC coverage is partial while workflow files are not discovered, so this control
  # cannot pass yet. A high-severity issue is a fail regardless of coverage.
  defp eval_iac_hygiene(ev) do
    %{
      id: "iac_hygiene",
      pillar: "Configuration Management",
      title: "Container and CI Configuration Hygiene",
      frameworks: %{iso27001: "A.8.9", nis2: "Art. 21(2)(e)", dora: "Art. 9"},
      status: iac_hygiene_status(ev),
      evidence:
        "#{ev.iac_high} high and #{ev.iac_medium} medium IaC issue(s); " <>
          "#{ev.iac_checked}/#{ev.total} repo(s) with complete IaC coverage.",
      remediate_label: "Review Repos",
      remediate_href: "/admin/repositories"
    }
  end

  defp eval_uptime_availability(monitors) do
    down = Enum.count(monitors, &(&1.is_up == false))
    total = length(monitors)

    status =
      cond do
        down > 0 -> :fail
        total == 0 -> :partial
        true -> :pass
      end

    %{
      id: "uptime_availability",
      pillar: "Continuity & Incident Response",
      title: "Continuous Availability Monitoring & Zero Active Outages",
      frameworks: %{
        iso27001: "A.5.29, A.5.30",
        nis2: "Art. 21(2)(c)",
        dora: "Art. 11"
      },
      status: status,
      evidence: "#{total} monitored endpoint(s); #{down} active outage(s).",
      remediate_label: "Open Uptime",
      remediate_href: "/uptime"
    }
  end

  defp eval_alert_routing(chatops) do
    enabled_rules = Rules.list_rules() |> Enum.count(& &1.enabled)
    active_chatops = chatops |> Map.values() |> Enum.count(&(&1.enabled? and &1.ready?))

    status =
      cond do
        enabled_rules > 0 and active_chatops > 0 -> :pass
        enabled_rules > 0 -> :partial
        true -> :fail
      end

    %{
      id: "alert_routing",
      pillar: "Continuity & Incident Response",
      title: "Automated Incident Alerting & Escalation Routing",
      frameworks: %{
        iso27001: "A.5.24, A.5.25",
        nis2: "Art. 21(2)(b)",
        dora: "Art. 17"
      },
      status: status,
      evidence:
        "#{enabled_rules} active routing rule(s); #{active_chatops} active ChatOps channel(s).",
      remediate_label: "Configure Routing",
      remediate_href: "/admin/settings/notifications"
    }
  end

  defp outside_company?(%{type: type}), do: type in [:contractor, :partner]
  defp outside_company?(_), do: false

  defp eval_agency_and_critical_docs(apps) do
    scoped =
      Enum.filter(apps, fn app ->
        app.criticality in ["mission_critical", "tier_1"] or
          app.code_custody not in ["internal", "unknown", nil] or
          outside_company?(app.maintainer_organization)
      end)

    undoc_apps =
      Enum.filter(scoped, &(&1.documentation_status in [nil, "undocumented", "outdated"]))

    undoc = length(undoc_apps)
    total = length(scoped)
    unknown = Enum.count(apps, &(&1.code_custody in ["unknown", nil]))

    status =
      cond do
        total == 0 -> :not_assessed
        undoc == 0 -> :pass
        undoc < total -> :partial
        true -> :fail
      end

    items =
      undoc_apps
      |> Enum.take(10)
      |> Enum.map(fn app ->
        %{
          label: app.name,
          detail:
            "#{app.criticality} · #{app.code_custody || "internal"} · #{app.documentation_status || "undocumented"}",
          href: "/ownership/applications/#{app.id}/edit",
          accept_risk_href:
            "/admin/risk-exceptions?target_type=application&target_id=#{app.id}&finding_ref=missing_documentation&title=#{URI.encode_www_form("Missing Documentation: #{app.name}")}"
        }
      end)

    %{
      id: "supply_chain_docs",
      pillar: "Supply Chain & Third-Party",
      title: "Critical & Agency Application Runbook Documentation",
      frameworks: %{
        iso27001: "A.5.19, A.5.22",
        nis2: "Art. 21(2)(a), (c)",
        # DORA: no evidence of third-party (Art. 28-30) controls; shown as manual gap in qla.3
        dora: nil
      },
      status: status,
      evidence:
        "#{total - undoc}/#{total} critical or externally maintained app(s) documented." <>
          if(unknown > 0,
            do: " Code custody of #{unknown} app(s) is not known.",
            else: ""
          ),
      items: items,
      remediate_label: "Review Applications",
      remediate_href: "/ownership/landscape"
    }
  end

  defp eval_oidc_sso(oidc, required_for_all?) do
    %{
      id: "oidc_sso",
      pillar: "Identity & Access Control",
      title: "Single Sign-On (OIDC) Required",
      frameworks: %{
        iso27001: "A.5.15, A.8.5",
        nis2: "Art. 21(2)(i)",
        dora: "Art. 9(4)(c)"
      },
      status: if(oidc.ready? and required_for_all?, do: :pass, else: :partial),
      evidence: sso_evidence(oidc, required_for_all?),
      remediate_label: "Configure SSO",
      remediate_href: "/admin/settings/sso"
    }
  end

  defp sso_evidence(%{ready?: false}, _),
    do: "OIDC SSO not enabled (local password auth only)."

  defp sso_evidence(oidc, true),
    do:
      "Active via #{oidc.provider_label} and required for all users except break-glass accounts."

  defp sso_evidence(oidc, false),
    do: "Active via #{oidc.provider_label}, but not required for all users."

  defp eval_scoped_directory_sync(users) do
    scoped_users = Enum.reject(users, &(&1.role in [:admin, :editor, :viewer]))
    unlinked_users = Enum.filter(scoped_users, &is_nil(&1.person))
    unlinked = length(unlinked_users)
    total = length(scoped_users)

    status =
      cond do
        total == 0 -> :not_assessed
        unlinked == 0 -> :pass
        unlinked < total -> :partial
        true -> :fail
      end

    items =
      unlinked_users
      |> Enum.take(10)
      |> Enum.map(fn u ->
        %{
          label: u.email,
          detail: "Role: #{u.role} · No linked Person profile",
          href: "/admin/users",
          accept_risk_href: nil
        }
      end)

    %{
      id: "rbac_directory_sync",
      pillar: "Identity & Access Control",
      title: "Scoped RBAC User-to-Person Integrity",
      frameworks: %{
        iso27001: "A.5.18, A.8.2",
        nis2: "Art. 21(2)(i)",
        dora: "Art. 9(4)(c)"
      },
      status: status,
      evidence:
        "#{total - unlinked}/#{total} scoped user(s) linked to a Governance Person profile.",
      items: items,
      remediate_label: "Sync Users",
      remediate_href: "/admin/users"
    }
  end

  defp eval_risk_exceptions(all_exceptions) do
    expired_list = Enum.filter(all_exceptions, &(&1.status == "expired"))
    expired = length(expired_list)
    active = Enum.count(all_exceptions, &(&1.status == "active"))

    items =
      expired_list
      |> Enum.take(10)
      |> Enum.map(fn ex ->
        %{
          label: ex.title,
          detail: "#{ex.finding_ref} · Expired",
          href: "/admin/risk-exceptions",
          accept_risk_href: nil
        }
      end)

    %{
      id: "risk_exception_hygiene",
      pillar: "Identity & Access Control",
      title: "Formal Time-Bounded Risk Acceptance Hygiene",
      frameworks: %{
        iso27001: "A.5.1, Clause 6.1.3",
        nis2: "Art. 21(2)(a)",
        dora: "Art. 6"
      },
      status: if(expired == 0, do: :pass, else: :fail),
      evidence:
        "#{active} active risk exception(s); #{expired} expired exception(s) awaiting review.",
      items: items,
      remediate_label: "Manage Exceptions",
      remediate_href: "/admin/risk-exceptions"
    }
  end

  defp eval_drift_and_trends(drift_events, snapshots) do
    unacked = length(drift_events)
    has_snapshots? = snapshots != []

    status =
      cond do
        unacked > 0 -> :fail
        not has_snapshots? -> :partial
        true -> :pass
      end

    items =
      drift_events
      |> Enum.take(10)
      |> Enum.map(fn ev ->
        domain_name = (ev.domain && ev.domain.name) || "Domain ##{ev.domain_id}"

        %{
          label: domain_name,
          detail: "#{ev.drift_type} · #{ev.new_value || ev.previous_value || ev.severity}",
          href: "/domains/#{ev.domain_id}",
          accept_risk_href: nil
        }
      end)

    %{
      id: "drift_and_trends",
      pillar: "Change & Drift Monitoring",
      title: "Infrastructure Drift Review & Historical Audit Trail",
      frameworks: %{
        iso27001: "A.8.9, A.8.16",
        nis2: "Art. 21(2)(e), (f)",
        dora: "Art. 9"
      },
      status: status,
      evidence:
        "#{unacked} unacknowledged drift event(s); #{length(snapshots)} daily risk snapshot(s) in last 14d.",
      items: items,
      remediate_label: "Review Dashboard",
      remediate_href: "/dashboard"
    }
  end

  # ── Aggregation & Formatting ────────────────────────────────────────────────

  defp filter_by_scope(controls, in_scope) do
    Enum.filter(controls, fn c ->
      Enum.any?(in_scope, &(not is_nil(Map.get(c.frameworks, String.to_existing_atom(&1)))))
    end)
  end

  defp scope_status(%{applicable: true}), do: "in scope"
  defp scope_status(%{applicable: false}), do: "not in scope"
  defp scope_status(_), do: "not yet assessed"

  defp filter_by_framework(controls, "iso27001"),
    do: Enum.filter(controls, &(not is_nil(&1.frameworks.iso27001)))

  defp filter_by_framework(controls, "nis2"),
    do: Enum.filter(controls, &(not is_nil(&1.frameworks.nis2)))

  defp filter_by_framework(controls, "dora"),
    do: Enum.filter(controls, &(not is_nil(&1.frameworks.dora)))

  defp filter_by_framework(controls, _), do: controls

  defp summarize(controls, framework) do
    passing = Enum.count(controls, &(&1.status == :pass))
    partial = Enum.count(controls, &(&1.status == :partial))
    failing = Enum.count(controls, &(&1.status == :fail))

    %{
      evaluated_at: DateTime.utc_now(),
      framework: framework,
      passing_count: passing,
      partial_count: partial,
      failing_count: failing,
      not_assessed_count: Enum.count(controls, &(&1.status == :not_assessed)),
      controls: controls
    }
  end

  defp format_clauses(fw) do
    [
      if(fw.iso27001, do: "ISO: #{fw.iso27001}"),
      if(fw.nis2, do: "NIS2: #{fw.nis2}"),
      if(fw.dora, do: "DORA: #{fw.dora}")
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" · ")
  end

  defp framework_label("iso27001"), do: "ISO 27001:2022"
  defp framework_label("nis2"), do: "NIS2"
  defp framework_label("dora"), do: "DORA"
  defp framework_label(_), do: "ISO 27001 / NIS2 / DORA"

  @doc false
  def risk_exception_summary(now \\ DateTime.utc_now()) do
    all = RiskExceptions.list_risk_exceptions(status: "all")
    soon = DateTime.add(now, 30 * 86_400, :second)

    active = Enum.filter(all, &(&1.status == "active"))

    %{
      total: length(all),
      active: length(active),
      without_approver: Enum.count(active, &is_nil(&1.approved_by_id)),
      expiring_30_days:
        Enum.count(
          active,
          &(DateTime.compare(&1.expires_at, now) == :gt and
              DateTime.compare(&1.expires_at, soon) != :gt)
        ),
      expired: Enum.count(all, &(&1.status == "expired")),
      revoked: Enum.count(all, &(&1.status == "revoked"))
    }
  end

  defp exception_block(nil), do: "No risk exception data was collected."

  defp exception_block(r) do
    """
    - **Total recorded**: #{r.total}
    - **Active**: #{r.active} (without an approver: #{r.without_approver})
    - **Expiring within 30 days**: #{r.expiring_30_days}
    - **Expired**: #{r.expired}
    - **Revoked**: #{r.revoked}
    """
  end
end
