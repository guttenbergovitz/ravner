defmodule Ravner.Scans.SecurityRunner do
  @moduledoc """
  On-demand lean security scanner.

  A single `run_security_scan/2` entry point chains:

      HTTP probe via Req (tech, status, server, redirects)
        │
        ▼
      naabu (top-100 port discovery)
        │
        ▼
      nuclei (critical/high only, against the host's HTTP/HTTPS surface)

  Findings are persisted through `Ravner.SecurityScans` and the captured
  HTTP / port / tech data is upserted into `domain_metadata` so it composes
  with the rest of the domain page.
  """

  require Logger

  import Ecto.Query

  alias Ravner.Domains
  alias Ravner.Domains.Domain
  alias Ravner.Domains.TechEvidence
  alias Ravner.Notifications.FindingAlerts
  alias Ravner.Repo
  alias Ravner.SecurityScans
  alias Ravner.SecurityScans.SecurityScan
  alias Ravner.SystemCommand

  @naabu_timeout 120_000
  @nuclei_timeout 240_000

  # Global scan deadline (ms) - enforced across all phases
  # Light: 5 minutes (HTTP + CVE + TLS + ports)
  # Heavy: 10 minutes (HTTP + naabu + nuclei)
  @light_scan_deadline_ms 5 * 60 * 1000
  @heavy_scan_deadline_ms 10 * 60 * 1000

  # ─── Public API ───────────────────────────────────────────────────────────

  @doc """
  Runs a security scan for a domain, in `:light` or `:heavy` mode.

  - **Light** (default for scheduled scans): native HTTP probe + CVE lookup
    via OSV.dev. No external binaries, seconds per domain.
  - **Heavy**: full pipeline — HTTP probe → naabu → nuclei.
    Expensive OS processes; intended for on-demand use.

  Mode defaults to `ScanConfig.security_scan_mode` when not given.

  Persists findings, upserts derived metadata into `domain_metadata`, and
  reports `{:scan_progress, ...}` / `{:scan_done, :security_scan, ...}` to
  the calling LiveView pid.
  """
  @spec run_security_scan(integer(), pid() | nil, integer() | nil, :light | :heavy | nil) ::
          {:ok, SecurityScan.t()} | {:error, String.t()}
  def run_security_scan(domain_id, liveview_pid, user_id \\ nil, mode \\ nil) do
    mode = mode || scan_mode_from_config()
    tool = if mode == :heavy, do: "security_scan", else: "light_scan"

    with :ok <- authorize_scan(domain_id, user_id),
         {:ok, domain} <- fetch_domain_for_scan(domain_id),
         {:ok, scan} <- create_security_scan(domain_id, tool, domain.name) do
      send_progress(scan.id, 5, liveview_pid)

      Task.Supervisor.start_child(Ravner.ScanTaskSupervisor, fn ->
        if user_id, do: Ravner.ActivityLog.set_user(user_id)
        do_security_scan(scan, domain.name, liveview_pid, mode)
      end)

      {:ok, scan}
    end
  end

  @doc """
  Runs a security scan synchronously in the current process without spawning a task.
  Useful for bulk operations (e.g. `Task.async_stream`) and Oban background jobs.
  """
  @spec run_security_scan_sync(integer(), integer() | nil, :light | :heavy | nil) ::
          {:ok, SecurityScan.t()} | {:error, String.t()}
  def run_security_scan_sync(domain_id, user_id \\ nil, mode \\ nil) do
    if user_id, do: Ravner.ActivityLog.set_user(user_id)
    mode = mode || scan_mode_from_config()
    tool = if mode == :heavy, do: "security_scan", else: "light_scan"

    with :ok <- authorize_scan(domain_id, user_id),
         {:ok, domain} <- fetch_domain_for_scan(domain_id),
         {:ok, scan} <- create_security_scan(domain_id, tool, domain.name) do
      do_security_scan(scan, domain.name, nil, mode)
    end
  end

  @doc """
  Runs an on-demand breach and dark web infostealer intelligence scan.
  """
  @spec run_breach_scan(integer(), pid() | nil, integer() | nil) ::
          {:ok, SecurityScan.t()} | {:error, String.t()}
  def run_breach_scan(domain_id, liveview_pid, user_id \\ nil) do
    tool = "breach_lookup"

    with :ok <- authorize_scan(domain_id, user_id),
         {:ok, domain} <- fetch_domain_for_scan(domain_id),
         {:ok, scan} <- create_security_scan(domain_id, tool, domain.name) do
      send_progress(scan.id, 10, liveview_pid)

      Task.Supervisor.start_child(Ravner.ScanTaskSupervisor, fn ->
        if user_id, do: Ravner.ActivityLog.set_user(user_id)
        do_breach_scan(scan, domain.name, liveview_pid)
      end)

      {:ok, scan}
    end
  end

  defp authorize_scan(_domain_id, nil), do: :ok

  defp authorize_scan(domain_id, user_id) do
    user = Ravner.Accounts.get_user!(user_id)

    if Ravner.Accounts.ScopeResolver.can_scan_domain?(user, domain_id) do
      :ok
    else
      {:error, "Unauthorized to scan this domain"}
    end
  rescue
    _ -> {:error, "User not found or unauthorized"}
  end

  defp scan_mode_from_config do
    case Ravner.ScanConfig.get().security_scan_mode do
      "heavy" -> :heavy
      _ -> :light
    end
  end

  # ─── Domain / scan helpers ────────────────────────────────────────────────

  defp fetch_domain_for_scan(domain_id) do
    case Repo.get(Domain, domain_id) do
      nil -> {:error, "Domain not found"}
      domain -> {:ok, domain}
    end
  end

  defp create_security_scan(domain_id, tool, target) do
    case SecurityScans.start_scan(%{
           domain_id: domain_id,
           tool: tool,
           status: "running",
           target: target,
           started_at: DateTime.utc_now()
         }) do
      {:ok, scan} ->
        {:ok, scan}

      {:error, :already_running} ->
        {:error, "A security scan is already running for this domain."}

      {:error, changeset} ->
        Logger.error("Failed to create security scan: #{inspect(changeset.errors)}")
        {:error, "Failed to create security scan"}
    end
  end

  defp send_progress(scan_id, progress, liveview_pid) do
    # Persist progress to DB so UI re-fetches correct state
    case Repo.get(SecurityScan, scan_id) do
      nil -> :ok
      scan -> SecurityScans.update_scan(scan, %{progress: progress})
    end

    if is_pid(liveview_pid), do: send(liveview_pid, {:scan_progress, scan_id, progress})
  end

  # ─── Lean security scan runner ────────────────────────────────────────────

  defp do_security_scan(scan, domain_name, liveview_pid, mode) do
    send_progress(scan.id, 5, liveview_pid)

    # Calculate global deadline for this scan
    deadline_ms = if mode == :heavy, do: @heavy_scan_deadline_ms, else: @light_scan_deadline_ms
    deadline = System.monotonic_time(:millisecond) + deadline_ms

    case mode do
      :light -> run_light_pipeline(scan, domain_name, liveview_pid, deadline)
      :heavy -> run_heavy_pipeline(scan, domain_name, liveview_pid, deadline)
    end
  rescue
    ErlangError ->
      fail_scan(scan, "scanner executable not found or failed to run", liveview_pid)

    e ->
      fail_scan(scan, "unexpected error during scan: #{inspect(e)}", liveview_pid)
  end

  # Returns :ok if deadline not exceeded, {:error, :deadline_exceeded} otherwise
  defp check_deadline(deadline) do
    if System.monotonic_time(:millisecond) < deadline do
      :ok
    else
      {:error, :deadline_exceeded}
    end
  end

  defp do_breach_scan(scan, domain_name, liveview_pid) do
    send_progress(scan.id, 25, liveview_pid)

    Ravner.ActivityLog.emit(
      :step,
      "Security — checking dark web infostealer logs for #{domain_name}…"
    )

    send_progress(scan.id, 50, liveview_pid)

    case Ravner.Scans.BreachLookup.lookup(domain_name) do
      {:ok, stats, findings} ->
        send_progress(scan.id, 85, liveview_pid)

        summary =
          cond do
            stats.employees > 0 ->
              "#{stats.heat_label}: #{stats.employees} compromised employees, #{stats.users} users"

            stats.users > 0 ->
              "#{stats.heat_label}: #{stats.users} compromised customer accounts"

            true ->
              "Clean: no infostealer records detected in dark web logs"
          end

        new = Enum.filter(findings, &Ravner.BreachFindingCtx.grown?(domain_name, &1.detail))

        if findings != [] do
          Enum.each(findings, &persist_breach_finding(&1, domain_name))
        else
          Ravner.ActivityLog.emit(:step, "  ✓ #{summary}")
        end

        raw_output = Jason.encode!(stats)
        result = finalize_scan(scan, findings, raw_output, summary, liveview_pid)
        FindingAlerts.breach(scan.domain_id, domain_name, new)
        result

      {:error, reason} ->
        Ravner.ActivityLog.emit(:error, "Dark web breach lookup failed: #{reason}")
        fail_scan(scan, reason, liveview_pid)
    end
  rescue
    e ->
      fail_scan(scan, "unexpected error during breach lookup: #{inspect(e)}", liveview_pid)
  end

  # Light: native HTTP probe + tech fingerprint + curated probes + CVE lookup + TLS/headers + port probe.
  defp run_light_pipeline(scan, domain_name, liveview_pid, deadline) do
    with :ok <- check_target(domain_name),
         :ok <- check_deadline(deadline),
         {probe_output, probe_metadata, target_url, http_phase} <-
           light_phase_http_probe(scan, domain_name, liveview_pid),
         :ok <- check_deadline(deadline),
         :ok <- light_phase_fingerprint(scan, target_url, liveview_pid),
         :ok <- check_deadline(deadline),
         {:ok, curated_findings, curated_phase} <-
           light_phase_curated_probes(scan, target_url, liveview_pid),
         :ok <- check_deadline(deadline),
         {:ok, cve_findings, cve_phase} <- light_phase_cve_lookup(scan, domain_name, liveview_pid),
         :ok <- check_deadline(deadline),
         {:ok, tls_header_findings, tls_phase} <-
           light_phase_tls_headers(scan, domain_name, probe_metadata, target_url, liveview_pid),
         :ok <- check_deadline(deadline),
         {:ok, open_ports, port_findings, port_phase} <-
           light_phase_port_probe(scan, domain_name, probe_metadata, liveview_pid) do
      apex? = apex_domain?(scan.domain_id)
      {mail_findings, mail_phase} = light_phase_mail(apex?, domain_name)

      {alias_findings, alias_phase} = light_phase_alias(domain_name)

      {disclosure_findings, disclosure_phase} =
        disclosure_check(apex?, target_url, curated_findings, http_phase, curated_phase)

      all_findings =
        port_findings ++
          cve_findings ++
          curated_findings ++
          tls_header_findings ++ mail_findings ++ disclosure_findings ++ alias_findings

      metadata_attrs =
        probe_metadata
        |> Map.put(:open_ports, open_ports)
        |> Map.put(:last_security_scan_at, DateTime.utc_now())
        |> maybe_put_ports_scanned(port_phase)

      persist_metadata(scan.domain_id, metadata_attrs)

      coverage =
        http_phase
        |> light_coverage(cve_phase, curated_phase, tls_phase, port_phase)
        |> put_phase("mail", mail_phase)
        |> put_phase("dns_alias", alias_phase)
        |> put_phase("security_txt", disclosure_phase)

      summary_parts =
        [
          if(cve_findings != [], do: "#{length(cve_findings)} CVEs", else: nil),
          phase_note(cve_phase, "CVE check"),
          phase_note(curated_phase, "exposure probes"),
          phase_note(http_phase, "HTTP probe"),
          phase_note(tls_phase, "TLS/header audit"),
          phase_note(port_phase, "port probe"),
          if(curated_findings != [], do: "#{length(curated_findings)} exposures", else: nil),
          if(port_findings != [], do: "#{length(port_findings)} exposed services", else: nil),
          if(tls_header_findings != [],
            do: "#{length(tls_header_findings)} TLS/header issues",
            else: nil
          ),
          phase_note(mail_phase, "mail records"),
          if(mail_findings != [], do: "#{length(mail_findings)} mail record issues", else: nil),
          if(disclosure_findings != [], do: "no security.txt", else: nil),
          phase_note(alias_phase, "DNS alias check"),
          if(alias_findings != [], do: "DNS alias leads nowhere", else: nil),
          "#{length(open_ports)} ports"
        ]
        |> Enum.reject(&is_nil/1)

      summary =
        if summary_parts == [],
          do: "Clean: no vulnerabilities detected",
          else: Enum.join(summary_parts, ", ")

      finalize_scan(scan, all_findings, probe_output, summary, liveview_pid, coverage)
    else
      {:error, :deadline_exceeded} ->
        fail_scan(scan, "scan exceeded 5 minute deadline", liveview_pid)

      {:error, reason} ->
        fail_scan(scan, reason, liveview_pid)
    end
  end

  # Summary text of a check that did not fully run.
  defp phase_note(%{"status" => status}, label) when status != "ok", do: "#{label} #{status}"
  defp phase_note(_phase, _label), do: nil

  # Mail records and security.txt are judged on apex domains only: subdomains inherit DMARC
  # from the apex, and reporting each of them would bury the real findings.
  defp apex_domain?(domain_id) do
    match?(%{type: :domain}, Ravner.Repo.get(Ravner.Domains.Domain, domain_id))
  end

  defp light_phase_mail(false, _domain_name), do: {[], nil}

  defp light_phase_mail(true, domain_name) do
    Ravner.ActivityLog.emit(:step, "Security (light) — Checking SPF and DMARC…")

    case Ravner.Scans.MailAudit.audit(domain_name) do
      {:ok, findings} -> {findings, %{"status" => "ok"}}
      {:error, reason} -> {[], %{"status" => "error", "reason" => reason}}
    end
  end

  # Runs for subdomains too: they are where forgotten aliases live.
  defp light_phase_alias(domain_name) do
    Ravner.ActivityLog.emit(:step, "Security (light) — Checking where the DNS alias leads…")

    case Ravner.Scans.AliasAudit.audit(domain_name) do
      {:ok, findings} ->
        emit_severe(findings)
        {findings, %{"status" => "ok"}}

      {:error, reason} ->
        {[], %{"status" => "error", "reason" => reason}}
    end
  end

  # A missing file is only known when the site answered and every probe ran.
  defp disclosure_check(true, target_url, curated, %{"status" => "ok"}, %{"status" => "ok"}) do
    published? = Enum.any?(curated, &(&1.detail["path"] == "/.well-known/security.txt"))

    findings =
      if published?,
        do: [],
        else: [
          %{
            severity: "info",
            title: "No security.txt published",
            target: target_url,
            detail: %{"source" => "security_txt"}
          }
        ]

    {findings, %{"status" => "ok"}}
  end

  defp disclosure_check(_apex?, _url, _curated, _http, _probes), do: {[], nil}

  defp put_phase(coverage, _name, nil), do: coverage
  defp put_phase(coverage, name, phase), do: put_in(coverage, ["phases", name], phase)

  defp light_phase_http_probe(scan, domain_name, liveview_pid) do
    Ravner.ActivityLog.emit(:step, "Security (light) — HTTP probe #{domain_name}…")
    send_progress(scan.id, 15, liveview_pid)
    {probe_output, probe_metadata, http_phase} = run_http_probe(scan)
    target_url = Ravner.Scans.Http.scan_target_url(domain_name, probe_metadata[:final_url])
    {probe_output, probe_metadata, target_url, http_phase}
  end

  defp light_phase_fingerprint(scan, target_url, liveview_pid) do
    Ravner.ActivityLog.emit(:step, "Security (light) — Fingerprinting technologies…")
    send_progress(scan.id, 30, liveview_pid)
    maybe_sync_light_tech_evidence(scan.domain_id, target_url)
    :ok
  end

  defp light_phase_curated_probes(scan, target_url, liveview_pid) do
    Ravner.ActivityLog.emit(
      :step,
      "Security (light) — Testing curated exposure probes (.env, .git, panels)…"
    )

    send_progress(scan.id, 45, liveview_pid)

    case Ravner.Scans.CuratedProbes.probe(target_url) do
      {:ok, curated_findings, %{probes: total, failed: failed}} ->
        Enum.each(curated_findings, fn f ->
          Ravner.ActivityLog.emit(:step, "  🚨 [#{f.severity}] #{f.title}")
        end)

        status =
          cond do
            failed == 0 -> "ok"
            failed == total -> "error"
            true -> "partial"
          end

        if failed > 0,
          do: Ravner.ActivityLog.emit(:step, "#{failed} of #{total} exposure probes did not run")

        {:ok, curated_findings,
         %{"status" => status, "failed_probes" => failed, "total_probes" => total}}

      {:error, reason} ->
        # A failed probe run is not "no exposures": record the phase as errored so the
        # merge keeps the previous curated findings instead of dropping them.
        Ravner.ActivityLog.emit(:step, "Exposure probes failed — result unverified")
        {:ok, [], %{"status" => "error", "reason" => to_string(reason)}}
    end
  end

  defp light_phase_cve_lookup(scan, domain_name, liveview_pid) do
    Ravner.ActivityLog.emit(:step, "Security (light) — CVE lookup via OSV.dev…")
    send_progress(scan.id, 65, liveview_pid)

    case Ravner.Scans.CveLookup.lookup_with_coverage(scan.domain_id, domain_name) do
      {:ok, cve_findings, cve_phase} ->
        if cve_findings != [] do
          Enum.each(Enum.take(cve_findings, 5), fn f ->
            Ravner.ActivityLog.emit(:step, "  [#{f.severity}] #{f.title}")
          end)

          if length(cve_findings) > 5 do
            Ravner.ActivityLog.emit(:step, "  … and #{length(cve_findings) - 5} more findings")
          end
        else
          Ravner.ActivityLog.emit(:step, cve_phase_message(cve_phase))
        end

        {:ok, cve_findings, cve_phase}

      {:error, reason, cve_phase} ->
        Logger.warning("CVE lookup unavailable for #{domain_name}: #{inspect(reason)}")
        Ravner.ActivityLog.emit(:step, "OSV.dev CVE lookup failed — result unverified")
        {:ok, [], cve_phase}
    end
  end

  defp cve_phase_message(%{"status" => "ok"}),
    do: "No known CVEs for detected technology versions"

  defp cve_phase_message(%{"status" => status, "reason" => reason}),
    do: "CVE check #{status}: #{reason}"

  defp cve_phase_message(%{"status" => status}), do: "CVE check #{status}"

  # Phases other than CVE and curated probes are recorded as ok: the runner does not yet
  # record their internal failures per phase, so a gap there is not visible in the coverage record.
  defp light_coverage(http_phase, cve_phase, curated_phase, tls_phase, port_phase) do
    %{
      "mode" => "light",
      "phases" => %{
        "http_probe" => http_phase,
        "curated_probes" => curated_phase,
        "cve" => cve_phase,
        "tls_headers" => tls_phase,
        "port_probe" => port_phase
      }
    }
  end

  defp light_phase_tls_headers(scan, domain_name, probe_metadata, target_url, liveview_pid) do
    Ravner.ActivityLog.emit(
      :step,
      "Security (light) — Auditing TLS protocols & security headers…"
    )

    send_progress(scan.id, 80, liveview_pid)

    case Ravner.Scans.TlsHeaderAudit.audit(domain_name,
           headers: probe_metadata[:headers],
           final_url: target_url
         ) do
      {:ok, tls_header_findings} ->
        emit_severe(tls_header_findings)
        {:ok, tls_header_findings, %{"status" => "ok"}}

      {:partial, tls_header_findings, reason} ->
        emit_severe(tls_header_findings)
        Ravner.ActivityLog.emit(:step, "Header audit failed — result partly unverified")
        {:ok, tls_header_findings, %{"status" => "partial", "reason" => reason}}

      {:error, reason} ->
        # The audit did not run: keep previous TLS/header findings, do not report clean.
        Ravner.ActivityLog.emit(:step, "TLS & header audit failed — result unverified")
        {:ok, [], %{"status" => "error", "reason" => to_string(reason)}}
    end
  end

  defp emit_severe(findings) do
    for f <- findings, f.severity in ["critical", "high"] do
      Ravner.ActivityLog.emit(:step, "  🚨 [#{f.severity}] #{f.title}")
    end
  end

  # Ports count as measured only when the port probe succeeded.
  defp maybe_put_ports_scanned(attrs, %{"status" => "ok"}),
    do: Map.put(attrs, :ports_scanned_at, DateTime.utc_now())

  defp maybe_put_ports_scanned(attrs, _phase), do: attrs

  defp light_phase_port_probe(scan, domain_name, probe_metadata, liveview_pid) do
    Ravner.ActivityLog.emit(:step, "Security (light) — Probing ports & sensitive services…")
    send_progress(scan.id, 90, liveview_pid)

    base_ports = extract_port_from_url(probe_metadata[:final_url])

    case Ravner.Scans.PortProbe.probe(domain_name, base_ports: base_ports) do
      {:ok, open_ports, port_findings} ->
        Enum.each(port_findings, fn f ->
          Ravner.ActivityLog.emit(:step, "  🚨 [#{f.severity}] #{f.title}")
        end)

        {:ok, open_ports, port_findings, %{"status" => "ok"}}

      {:error, reason} ->
        # Ports were not probed: keep the base port, do not report the service as clean.
        Ravner.ActivityLog.emit(:step, "Port probe failed — result unverified")

        {:ok, base_ports, [], %{"status" => "error", "reason" => to_string(reason)}}
    end
  end

  defp maybe_sync_light_tech_evidence(domain_id, target_url) do
    case Ravner.Scans.TechFingerprint.fingerprint_url(target_url) do
      {:ok, new_evidence} when new_evidence != [] ->
        existing =
          TechEvidence
          |> where([e], e.domain_id == ^domain_id)
          |> Repo.all()
          |> Enum.map(fn e ->
            %{
              "name" => e.name,
              "version" => e.version,
              "confidence" => e.confidence,
              "source" => e.source
            }
          end)

        merged =
          (new_evidence ++ existing)
          |> Enum.uniq_by(fn e ->
            String.downcase(to_string(e[:name] || e["name"]))
          end)

        Domains.sync_tech_evidence(domain_id, merged)

      _ ->
        :ok
    end
  rescue
    e ->
      Logger.debug("Tech fingerprinting during light scan failed: #{inspect(e)}")
      :ok
  end

  # Private, loopback and metadata targets are refused before any tool runs. The external
  # tools (naabu, nuclei, katana) resolve names themselves, so they cannot be pinned here.
  defp check_target(domain_name) do
    case Ravner.Scans.TargetGuard.check("https://#{domain_name}") do
      :ok -> :ok
      {:error, reason} -> {:error, "target refused: #{reason}"}
    end
  end

  # Heavy: full pipeline with naabu port discovery + nuclei.
  defp run_heavy_pipeline(scan, domain_name, liveview_pid, deadline) do
    config = Ravner.ScanConfig.get()
    active_scanner = config.security_scanner

    with :ok <- check_target(domain_name),
         :ok <- check_deadline(deadline),
         :ok <- check_binary("naabu"),
         :ok <- check_binary(active_scanner) do
      run_pipeline(scan, domain_name, liveview_pid, config, deadline)
    else
      {:error, :deadline_exceeded} ->
        fail_scan(scan, "scan exceeded 10 minute deadline", liveview_pid)

      {:error, reason} ->
        fail_scan(scan, reason, liveview_pid)
    end
  end

  defp run_pipeline(scan, domain_name, liveview_pid, config, deadline) do
    Ravner.ActivityLog.emit(:step, "Security — HTTP fingerprinting #{domain_name}…")
    send_progress(scan.id, 10, liveview_pid)
    {httpx_output, httpx_metadata, http_phase} = run_http_probe(scan)
    log_detected_http_tech(httpx_metadata)

    active_scanner = config.security_scanner

    with :ok <- check_deadline(deadline),
         {:ok, naabu_output, ports, naabu_findings} <-
           run_naabu_phase(scan.id, domain_name, httpx_metadata, liveview_pid),
         :ok <- check_deadline(deadline),
         {:ok, scanner_findings} <-
           run_vuln_scanner_phase(scan, domain_name, config, httpx_metadata, liveview_pid) do
      send_progress(scan.id, 90, liveview_pid)
      log_scanner_findings(scanner_findings)

      all_findings = naabu_findings ++ scanner_findings
      summary = "#{length(ports)} open ports, #{length(scanner_findings)} findings"

      metadata_attrs =
        httpx_metadata
        |> Map.put(:open_ports, ports)
        |> Map.put(:last_security_scan_at, DateTime.utc_now())
        |> Map.put(:ports_scanned_at, DateTime.utc_now())

      persist_metadata(scan.domain_id, metadata_attrs)

      coverage = %{
        "mode" => "heavy",
        "phases" => %{
          "http_probe" => http_phase,
          "naabu" => %{"status" => "ok"},
          "scanner" => %{"status" => "ok", "name" => active_scanner}
        }
      }

      finalize_scan(
        scan,
        all_findings,
        naabu_output <> "\n---\n" <> httpx_output,
        summary,
        liveview_pid,
        coverage
      )
    else
      {:error, :deadline_exceeded} ->
        fail_scan(scan, "scan exceeded 10 minute deadline", liveview_pid)

      {:error, :naabu, reason} ->
        Ravner.ActivityLog.emit(:error, "Port scan failed: #{reason}")
        fail_scan(scan, "naabu: #{reason}", liveview_pid)

      {:error, :scanner, reason} ->
        Ravner.ActivityLog.emit(:error, "#{active_scanner} failed: #{reason}")
        fail_scan(scan, "#{active_scanner}: #{reason}", liveview_pid)
    end
  end

  defp persist_breach_finding(f, domain_name) do
    attrs = %{
      domain: domain_name,
      title: f.title,
      severity: f.severity,
      detail: f.detail,
      source: Map.get(f.detail, "source"),
      external_id: Map.get(f.detail, "external_id")
    }

    case Ravner.BreachFindingCtx.upsert_finding(attrs) do
      {:ok, _} ->
        :ok

      {:error, changeset} ->
        Logger.error("Failed to upsert breach finding: #{inspect(changeset.errors)}")
    end

    Ravner.ActivityLog.emit(:step, "  🚨 [#{f.severity}] #{f.title}")
  end

  defp log_detected_http_tech(httpx_metadata) do
    server = httpx_metadata[:server_header]
    tech = httpx_metadata[:tech_stack] || []

    if server || tech != [] do
      tech_info = if tech != [], do: " [#{Enum.join(tech, ", ")}]", else: ""
      Ravner.ActivityLog.emit(:step, "Detected: #{server || "unknown server"}#{tech_info}")
    end
  end

  defp run_naabu_phase(scan_id, domain_name, httpx_metadata, liveview_pid) do
    Ravner.ActivityLog.emit(:step, "Security — port scanning #{domain_name} (top 100)…")
    send_progress(scan_id, 35, liveview_pid)

    case run_naabu(domain_name) do
      {:ok, naabu_output, ports} ->
        naabu_findings = SecurityScans.parse_naabu_output(naabu_output)
        ports = if ports == [], do: extract_port_from_url(httpx_metadata[:final_url]), else: ports
        port_info = if ports != [], do: ": #{Enum.join(ports, ", ")}", else: ""
        Ravner.ActivityLog.emit(:step, "Found #{length(ports)} open ports#{port_info}")
        {:ok, naabu_output, ports, naabu_findings}

      {:error, reason} ->
        {:error, :naabu, reason}
    end
  end

  defp run_vuln_scanner_phase(scan, domain_name, config, httpx_metadata, liveview_pid) do
    adapter = Ravner.Scans.VulnerabilityScanner.adapter_for(config.security_scanner)
    Ravner.ActivityLog.emit(:step, "Security — running #{adapter.name()} vulnerability scan…")
    send_progress(scan.id, 60, liveview_pid)

    result =
      adapter.scan(domain_name,
        domain_id: scan.domain_id,
        config: config,
        httpx_metadata: httpx_metadata,
        timeout: @nuclei_timeout
      )

    case result do
      {:ok, findings} -> {:ok, findings}
      {:error, reason} -> {:error, :scanner, reason}
    end
  end

  defp log_scanner_findings([]) do
    Ravner.ActivityLog.emit(:step, "No vulnerabilities found — clean scan")
  end

  defp log_scanner_findings(scanner_findings) do
    Enum.each(Enum.take(scanner_findings, 5), fn f ->
      severity = f[:severity] || f["severity"] || "medium"
      name = f[:title] || f["name"] || f["template_id"] || "unknown"
      Ravner.ActivityLog.emit(:step, "  ⚠ [#{severity}] #{name}")
    end)

    if length(scanner_findings) > 5 do
      Ravner.ActivityLog.emit(:step, "  … and #{length(scanner_findings) - 5} more findings")
    end
  end

  # ─── Phase implementations ────────────────────────────────────────────────

  defp run_http_probe(scan) do
    case Ravner.Scans.Http.run_httpx_scan(scan.domain_id) do
      {:ok, %{error: reason}} ->
        {"", %{}, http_phase_error(reason)}

      {:ok, data} ->
        raw =
          data
          |> Map.take([:http_status, :final_url, :server_header, :tech_stack, :hosting_platform])
          |> Jason.encode!()

        metadata =
          %{
            tech_stack: data.tech_stack || [],
            http_status: data.http_status,
            final_url: data.final_url,
            server_header: data.server_header,
            headers: data.security_headers,
            hosting_platform: data.hosting_platform
          }
          |> drop_empty()

        {raw, metadata, %{"status" => "ok"}}

      {:error, reason} ->
        {"", %{}, http_phase_error(reason)}
    end
  end

  # The HTTP probe did not run: the scan continues without its data, so the phase is
  # recorded as an error and the scan is not reported as complete.
  defp http_phase_error(reason) do
    %{"status" => "error", "reason" => if(is_binary(reason), do: reason, else: inspect(reason))}
  end

  defp run_naabu(domain_name) do
    if Ravner.Scans.valid_hostname?(domain_name) do
      do_run_naabu(domain_name)
    else
      {:error, "naabu target is not a valid hostname"}
    end
  end

  defp do_run_naabu(domain_name) do
    args = [
      "-host",
      domain_name,
      "-json",
      "-silent",
      "-stream",
      "-top-ports",
      "100",
      "-retries",
      "1"
    ]

    case SystemCommand.run_with_timeout("naabu", args, @naabu_timeout) do
      {output, 0} ->
        {:ok, output, extract_ports_from_naabu(output)}

      {:error, :timeout} ->
        {:error, "timed out after #{@naabu_timeout}ms"}

      {:error, reason} ->
        {:error, reason}

      {output, code} ->
        {:error, "exited with code #{code}: #{String.slice(output, 0, 200)}"}
    end
  end

  # ─── Output extraction ────────────────────────────────────────────────────

  defp extract_port_from_url(nil), do: []

  defp extract_port_from_url(url) do
    uri = URI.parse(url)

    case uri.port do
      nil -> []
      port -> [port]
    end
  end

  defp drop_empty(map) do
    map
    |> Enum.reject(fn
      {_k, nil} -> true
      {_k, ""} -> true
      {_k, []} -> true
      _ -> false
    end)
    |> Map.new()
  end

  defp extract_ports_from_naabu(output) do
    output
    |> String.split("\n")
    |> Enum.reject(&(&1 == ""))
    |> Enum.flat_map(fn line ->
      case Jason.decode(line) do
        {:ok, %{"port" => port}} when is_integer(port) -> [port]
        _ -> []
      end
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp persist_metadata(_domain_id, attrs) when map_size(attrs) == 0, do: :ok

  defp persist_metadata(domain_id, attrs) do
    case Domains.upsert_domain_metadata(domain_id, attrs) do
      {:ok, _} ->
        Ravner.Governance.RiskScore.recalculate_for_domain(domain_id)
        :ok

      {:error, changeset} ->
        Logger.warning(
          "Failed to upsert domain_metadata for #{domain_id}: #{inspect(changeset.errors)}"
        )

        :ok
    end
  end

  # ─── Binary / template helpers ────────────────────────────────────────────

  defp check_binary(name) do
    if System.find_executable(name) do
      :ok
    else
      {:error, "#{name} executable not found. Install it or use the container image."}
    end
  end

  # ─── Scan lifecycle helpers ───────────────────────────────────────────────

  # Raw tool output is kept for debugging. Cap it so one scan cannot write megabytes.
  @max_raw_output_bytes 200_000

  defp truncate_raw(raw) when is_binary(raw) and byte_size(raw) > @max_raw_output_bytes,
    do: binary_part(raw, 0, @max_raw_output_bytes)

  defp truncate_raw(raw), do: raw

  defp finalize_scan(scan, findings, raw_output, summary, liveview_pid, coverage \\ nil) do
    raw_output = truncate_raw(raw_output)

    # Wrap update + findings insert in a transaction to ensure atomicity
    result =
      Repo.transaction(fn ->
        case SecurityScans.update_scan(
               scan,
               Map.merge(
                 %{
                   status: "completed",
                   completed_at: DateTime.utc_now(),
                   progress: 100,
                   raw_output: raw_output,
                   summary: summary
                 },
                 coverage_attrs(coverage)
               )
             ) do
          {:ok, updated_scan} ->
            case SecurityScans.create_findings_batch(scan.id, findings) do
              {:ok, _count} -> updated_scan
              {:error, reason} -> Repo.rollback({:findings_insert_failed, reason})
            end

          {:error, changeset} ->
            Repo.rollback({:scan_update_failed, changeset})
        end
      end)

    case result do
      {:ok, updated_scan} ->
        Ravner.SecurityScans.FindingHistory.record_domain_scan(updated_scan)

        # Prune old scans now that we have a fresh successful one
        SecurityScans.prune_old_scans(scan.domain_id)

        # Recalculate cyber risk score with newly committed findings and scan attributes
        Ravner.Governance.RiskScore.recalculate_for_domain(scan.domain_id)

        Ravner.ActivityLog.emit(:done, "Security scan done — #{summary}")

        final_scan = SecurityScans.get_scan!(updated_scan.id)

        if is_pid(liveview_pid),
          do: send(liveview_pid, {:scan_done, :security_scan, {:ok, final_scan}})

        SecurityScans.broadcast_scan_changed(scan.domain_id)

        {:ok, final_scan}

      {:error, reason} ->
        Logger.error("Failed to finalize scan #{scan.id}: #{inspect(reason)}")
        fail_scan(scan, "Failed to save scan results", liveview_pid)
    end
  end

  defp coverage_attrs(nil), do: %{}

  defp coverage_attrs(coverage) do
    %{coverage: coverage, reliability: Ravner.Scans.Coverage.reliability(coverage)}
  end

  defp fail_scan(scan, message, liveview_pid) do
    Logger.warning("Security scan #{scan.id} failed: #{message}")

    # Truncate error message to keep DB/UI readable (500 chars max)
    truncated_message = truncate_error(message, 500)

    SecurityScans.update_scan(scan, %{
      status: "failed",
      completed_at: DateTime.utc_now(),
      progress: 100,
      error_message: truncated_message
    })

    if is_pid(liveview_pid),
      do: send(liveview_pid, {:scan_done, :security_scan, {:error, truncated_message}})

    SecurityScans.broadcast_scan_changed(scan.domain_id)

    {:error, truncated_message}
  end

  # Truncate error messages to keep them readable
  defp truncate_error(msg, max_len) when is_binary(msg) and byte_size(msg) > max_len do
    String.slice(msg, 0, max_len - 3) <> "..."
  end

  defp truncate_error(msg, _max_len) when is_binary(msg), do: msg
  defp truncate_error(msg, _max_len), do: inspect(msg) |> String.slice(0, 500)
end
