defmodule RavnerWeb.DomainLive.ShowTechnicalTab do
  @moduledoc """
  Functional components for the Technical Overview tab of `RavnerWeb.DomainLive.Show`.
  """
  use RavnerWeb, :html

  import RavnerWeb.DomainComponents

  attr :domain, :map, required: true
  attr :domain_class, :any, required: true
  attr :current_scope, :map, default: nil
  attr :can_manage?, :boolean, required: true
  attr :can_scan?, :boolean, required: true
  attr :escalation_chain, :map, required: true
  attr :primary_repo, :map, default: nil
  attr :domain_repos, :list, default: []
  attr :project_repos, :list, default: []
  attr :scan_coverage, :map, default: nil

  def domain_technical_tab(assigns) do
    ~H"""
    <RavnerWeb.DS.card id="technical-details-card" class="p-6">
      <div class="flex flex-wrap items-start justify-between gap-3">
        <RavnerWeb.DS.panel_title>Technical summary</RavnerWeb.DS.panel_title>
        <RavnerWeb.DS.text_link patch={~p"/domains/#{@domain.id}?tab=governance"}>
          Manage ownership
        </RavnerWeb.DS.text_link>
      </div>

      <div class="mt-5 grid grid-cols-2 gap-6 sm:grid-cols-4">
        <RavnerWeb.DS.fact label="URL">
          <span :if={@domain.url} class="break-all">{@domain.url}</span>
          <span :if={!@domain.url} class="text-(--muted)">—</span>
        </RavnerWeb.DS.fact>
        <RavnerWeb.DS.fact label="HTTP status">
          <.http_status class={@domain_class} />
        </RavnerWeb.DS.fact>
        <RavnerWeb.DS.fact label="Technical">
          <.technical_status_indicator status={@domain.technical_status} />
        </RavnerWeb.DS.fact>
        <RavnerWeb.DS.fact label="Lifecycle">
          <.live_component
            module={RavnerWeb.DomainLive.LifecycleDropdown}
            id="lifecycle-dropdown"
            domain={@domain}
            current_scope={@current_scope}
            can_manage?={@can_manage?}
          />
        </RavnerWeb.DS.fact>
      </div>

      <div class="mt-6 flex flex-wrap gap-x-8 gap-y-4 border-t border-(--border) pt-5 text-sm">
        <RavnerWeb.DS.fact label="Brand">
          <RavnerWeb.DS.text_link
            :if={@escalation_chain.level_3_brand.brand}
            navigate={~p"/ownership/brands/#{@escalation_chain.level_3_brand.brand.id}"}
          >
            {@escalation_chain.level_3_brand.brand.display_name ||
              @escalation_chain.level_3_brand.brand.name}
          </RavnerWeb.DS.text_link>
          <span :if={!@escalation_chain.level_3_brand.brand} class="text-(--muted)">None</span>
        </RavnerWeb.DS.fact>

        <RavnerWeb.DS.fact label="Organization">
          <RavnerWeb.DS.text_link
            :if={@escalation_chain.level_2_organization.organization}
            navigate={
              ~p"/ownership/organizations/#{@escalation_chain.level_2_organization.organization.id}"
            }
          >
            {@escalation_chain.level_2_organization.organization.display_name ||
              @escalation_chain.level_2_organization.organization.name}
          </RavnerWeb.DS.text_link>
          <span :if={!@escalation_chain.level_2_organization.organization} class="text-(--muted)">
            None
          </span>
        </RavnerWeb.DS.fact>

        <RavnerWeb.DS.fact label="Project">
          <span :if={@escalation_chain.level_1_project.project}>
            {@escalation_chain.level_1_project.project.name}
          </span>
          <span :if={!@escalation_chain.level_1_project.project} class="text-(--muted)">None</span>
        </RavnerWeb.DS.fact>

        <RavnerWeb.DS.fact label="Repository">
          <%= cond do %>
            <% @primary_repo -> %>
              <a
                href={@primary_repo.url}
                target="_blank"
                rel="noopener noreferrer"
                class="inline-flex items-center gap-1 hover:underline"
              >
                <span class="truncate">{@primary_repo.external_id || @primary_repo.url}</span>
                <.icon name="hero-arrow-top-right-on-square" class="size-3 text-(--muted)" />
              </a>
              <span :if={length(@domain_repos) > 1} class="text-xs text-(--muted)">
                (+{length(@domain_repos) - 1})
              </span>
            <% @domain.repository_url -> %>
              <a
                href={@domain.repository_url}
                target="_blank"
                rel="noopener noreferrer"
                class="inline-flex items-center gap-1 hover:underline"
              >
                <span class="truncate">{@domain.repository_url}</span>
              </a>
            <% @can_manage? -> %>
              <RavnerWeb.DS.button size={:xs} phx-click="open_link_repo">+ Link</RavnerWeb.DS.button>
            <% true -> %>
              <span class="text-(--muted)">—</span>
          <% end %>
        </RavnerWeb.DS.fact>

        <RavnerWeb.DS.fact label="Application">
          <%= if @domain.application do %>
            <div class="flex flex-wrap items-center gap-2">
              <RavnerWeb.DS.tag>{@domain.application.app_type}</RavnerWeb.DS.tag>
              <RavnerWeb.DS.text_link
                navigate={
                  if @domain.project_id,
                    do: ~p"/ownership/projects/#{@domain.project_id}?tab=landscape",
                    else: ~p"/ownership/landscape"
                }
                title={"Criticality: #{@domain.application.criticality}"}
              >
                {@domain.application.name}
              </RavnerWeb.DS.text_link>
            </div>
          <% else %>
            <span class="text-(--muted)">None</span>
          <% end %>
        </RavnerWeb.DS.fact>

        <RavnerWeb.DS.fact label="Registrar">
          <span :if={@domain.registrar}>{@domain.registrar.name}</span>
          <span :if={!@domain.registrar} class="text-(--muted)">
            {@domain.domain_registrar || "—"}
          </span>
        </RavnerWeb.DS.fact>
      </div>
    </RavnerWeb.DS.card>

    <RavnerWeb.DS.card id="cyber-risk-posture-card" class="mt-6 p-6">
      <div class="flex flex-wrap items-start justify-between gap-3">
        <div>
          <RavnerWeb.DS.panel_title>Cyber risk</RavnerWeb.DS.panel_title>
          <p class="mt-1 text-sm text-(--muted)">
            Executive summary of the risk index, built from web, network and repository scans.
          </p>
        </div>
        <RavnerWeb.DS.button
          :if={!Ravner.Domains.Domain.hide_scoring?(@domain)}
          id="recalculate-risk-btn"
          size={:xs}
          phx-click="recalculate_risk"
          title="Recalculate the risk score across the domain and attached repositories"
        >
          <.icon name="hero-arrow-path" class="size-3.5" /> Recalculate posture
        </RavnerWeb.DS.button>
      </div>

      <%= if Ravner.Domains.Domain.hide_scoring?(@domain) do %>
        <RavnerWeb.DS.empty_block title="Risk scoring not applicable" class="mt-5">
          <%= if Ravner.Domains.Domain.redirect?(@domain) do %>
            Redirect domains inherit security posture from their target.
          <% else %>
            Placeholder domains are not scanned. Change the lifecycle state to enable scoring.
          <% end %>
        </RavnerWeb.DS.empty_block>
      <% else %>
        <% meta = @domain.domain_metadata || %Ravner.Domains.DomainMetadata{} %>
        <% grade = meta.risk_grade || "N/A" %>
        <% score = meta.risk_score %>
        <% deductions = meta.risk_deductions || %{} %>
        <% drivers =
          cond do
            meta.risk_drivers != [] -> meta.risk_drivers
            is_nil(score) -> ["No scans or probes recorded yet. Scoring is pending the first scan."]
            true -> []
          end %>

        <div :if={@scan_coverage} id="scan-reliability" class="mt-5 text-sm text-(--muted)">
          Last surface scan: <span class="font-semibold">{@scan_coverage.reliability}</span>
          <span :if={@scan_coverage.mode}>({@scan_coverage.mode} mode)</span>
          <ul :if={@scan_coverage.gaps != []} class="mt-1 list-disc pl-5">
            <li :for={gap <- @scan_coverage.gaps}>{gap}</li>
          </ul>
        </div>

        <div class="mt-5 grid gap-6 lg:grid-cols-12">
          <div class="flex flex-col gap-4 lg:col-span-4">
            <div class="flex flex-wrap items-end gap-4">
              <p class="font-display text-4xl text-(--text-strong)">
                {grade}<RavnerWeb.DomainComponents.incomplete_mark
                  incomplete={meta.risk_incomplete}
                  coverage={meta.risk_coverage}
                  gaps={(@scan_coverage && @scan_coverage.gaps) || []}
                />
              </p>
              <div class="min-w-0 break-words">
                <p class="font-display text-2xl text-(--text-strong)">
                  {score || "—"}
                  <span class="text-sm text-(--muted)">/ 100</span>
                </p>
                <p class="text-sm text-(--muted)">{posture_label(score, grade)}</p>
              </div>
            </div>
            <RavnerWeb.DS.meter value={if is_integer(score), do: score, else: 0} />
            <div class="flex flex-wrap gap-2">
              <RavnerWeb.DS.status_badge tone={Ravner.Governance.RiskScore.tone(grade)}>
                Grade {grade}
              </RavnerWeb.DS.status_badge>
            </div>
          </div>

          <div class="grid grid-cols-2 gap-3 min-w-0 xl:grid-cols-3 lg:col-span-8">
            <RavnerWeb.DS.metric
              label="CVE vulnerabilities"
              size="sm"
              value={deduction_value(score, deductions, "vulnerabilities", "Clean")}
              note={deduction_note(score)}
            />
            <RavnerWeb.DS.metric
              label="VCS secret leaks"
              size="sm"
              value={deduction_value(score, deductions, "secrets", "Clean")}
              note={deduction_note(score)}
            />
            <RavnerWeb.DS.metric
              label="TLS and SSL hygiene"
              size="sm"
              value={deduction_value(score, deductions, "ssl", "Valid")}
              note={deduction_note(score)}
            />
            <RavnerWeb.DS.metric
              label="HTTP headers"
              size="sm"
              value={deduction_value(score, deductions, "headers", "Hardened")}
              note={deduction_note(score)}
            />
            <RavnerWeb.DS.metric
              label="Uptime availability"
              size="sm"
              value={deduction_value(score, deductions, "uptime", "Healthy")}
              note={deduction_note(score)}
            />
            <RavnerWeb.DS.metric
              label="Open admin ports"
              size="sm"
              value={deduction_value(score, deductions, "ports", "Filtered")}
              note={deduction_note(score)}
            />
          </div>
        </div>

        <%= if drivers != [] do %>
          <div class="mt-6 border-t border-(--border) pt-5">
            <p class="text-sm font-semibold text-(--text-strong)">
              Key risk drivers ({length(drivers)})
            </p>
            <ul class="mt-3 flex flex-col gap-2">
              <li :for={driver <- drivers} class="flex items-start gap-2 text-sm">
                <.icon
                  name="hero-exclamation-triangle"
                  class="mt-0.5 size-4 shrink-0 text-(--warning)"
                />
                <span class="font-mono text-xs text-(--text)">{driver}</span>
              </li>
            </ul>
          </div>
        <% else %>
          <div :if={is_integer(score)} class="mt-6">
            <RavnerWeb.DS.status_badge tone={:success}>
              No posture deductions. Baseline checks pass.
            </RavnerWeb.DS.status_badge>
          </div>
        <% end %>
      <% end %>
    </RavnerWeb.DS.card>

    <%= if @domain.domain_metadata do %>
      <RavnerWeb.DS.card class="mt-6 p-6">
        <RavnerWeb.DS.panel_title>HTTP</RavnerWeb.DS.panel_title>
        <%= case @domain_class do %>
          <% {:external_redirect, target} -> %>
            <p class="mt-3 text-sm text-(--muted)">
              Not applicable. Redirects to <span class="text-(--text-strong)">{target}</span>.
            </p>
          <% _ -> %>
            <div class="mt-5 grid grid-cols-2 gap-6">
              <RavnerWeb.DS.fact label="Status">
                <span :if={@domain.domain_metadata.http_status}>
                  {@domain.domain_metadata.http_status}
                </span>
                <span :if={!@domain.domain_metadata.http_status} class="text-(--muted)">—</span>
              </RavnerWeb.DS.fact>
              <RavnerWeb.DS.fact label="Server">
                <span :if={@domain.domain_metadata.server_header}>
                  {@domain.domain_metadata.server_header}
                </span>
                <span :if={!@domain.domain_metadata.server_header} class="text-(--muted)">—</span>
              </RavnerWeb.DS.fact>
            </div>
        <% end %>

        <div class="mt-5">
          <RavnerWeb.DS.fact label="Final URL">
            <a
              :if={@domain.domain_metadata.final_url}
              href={@domain.domain_metadata.final_url}
              target="_blank"
              rel="noopener noreferrer"
              class="inline-flex items-start gap-1.5 hover:underline"
            >
              <span>{@domain.domain_metadata.final_url}</span>
              <.icon
                name="hero-arrow-top-right-on-square"
                class="mt-0.5 size-3.5 shrink-0 text-(--muted)"
              />
            </a>
            <span :if={!@domain.domain_metadata.final_url} class="text-(--muted)">—</span>
          </RavnerWeb.DS.fact>
        </div>

        <div
          :if={@domain.domain_metadata.redirect_chain && @domain.domain_metadata.redirect_chain != []}
          class="mt-6 border-t border-(--border) pt-5"
        >
          <p class="text-sm font-semibold text-(--text-strong)">Redirect chain</p>
          <ol class="mt-3 flex flex-col gap-2">
            <li
              :for={hop <- @domain.domain_metadata.redirect_chain}
              class="flex items-center gap-3 text-sm"
            >
              <RavnerWeb.DS.tag>{hop["status"]}</RavnerWeb.DS.tag>
              <span class="truncate text-(--muted)">{hop["url"]}</span>
            </li>
          </ol>
        </div>

        <div
          :if={
            !match?({:external_redirect, _}, @domain_class) &&
              @domain.domain_metadata.security_headers &&
              @domain.domain_metadata.security_headers != %{}
          }
          class="mt-6 border-t border-(--border) pt-5"
        >
          <p class="text-sm font-semibold text-(--text-strong)">Security headers</p>
          <dl class="mt-3 flex flex-col gap-2 text-sm">
            <div
              :for={{key, val} <- @domain.domain_metadata.security_headers}
              class="flex items-center justify-between gap-3"
            >
              <dt class="text-(--muted)">{key}</dt>
              <dd>
                <RavnerWeb.DS.status_badge tone={if val, do: :success, else: :neutral}>
                  {if val, do: "Present", else: "Missing"}
                </RavnerWeb.DS.status_badge>
              </dd>
            </div>
          </dl>
        </div>

        <p :if={@domain.domain_metadata.http_scanned_at} class="mt-5 text-xs text-(--muted)">
          Scanned {DateTime.to_iso8601(@domain.domain_metadata.http_scanned_at)}
        </p>
      </RavnerWeb.DS.card>

      <RavnerWeb.DS.card :if={@domain.domain_metadata.ssl_valid_until} class="mt-6 p-6">
        <% days = @domain.domain_metadata.ssl_days_remaining %>
        <% expired = days != nil && days < 0 %>
        <% expiring_soon = days != nil && days <= 14 && !expired %>
        <div class="flex flex-wrap items-center justify-between gap-3">
          <RavnerWeb.DS.panel_title>SSL certificate</RavnerWeb.DS.panel_title>
          <RavnerWeb.DS.status_badge tone={
            cond do
              expired -> :danger
              expiring_soon -> :warning
              true -> :success
            end
          }>
            {if expired, do: "Expired", else: "#{days} days left"}
          </RavnerWeb.DS.status_badge>
        </div>

        <div class="mt-5 grid grid-cols-2 gap-6 text-sm">
          <RavnerWeb.DS.fact label="Subject" class="col-span-2">
            <span class="font-mono text-xs">{@domain.domain_metadata.ssl_subject}</span>
          </RavnerWeb.DS.fact>
          <RavnerWeb.DS.fact label="Issuer" class="col-span-2">
            {@domain.domain_metadata.ssl_issuer}
          </RavnerWeb.DS.fact>
          <RavnerWeb.DS.fact label="Valid from">
            <span :if={@domain.domain_metadata.ssl_valid_from}>
              {Calendar.strftime(@domain.domain_metadata.ssl_valid_from, "%Y-%m-%d")}
            </span>
          </RavnerWeb.DS.fact>
          <RavnerWeb.DS.fact label="Valid until">
            <span :if={@domain.domain_metadata.ssl_valid_until}>
              {Calendar.strftime(@domain.domain_metadata.ssl_valid_until, "%Y-%m-%d")}
            </span>
          </RavnerWeb.DS.fact>
        </div>
      </RavnerWeb.DS.card>
    <% end %>

    <%= if @domain.domain_metadata && (@domain.domain_metadata.ip_v4 != [] || @domain.domain_metadata.ip_v6 != [] || @domain.dns_records != []) do %>
      <RavnerWeb.DS.card class="mt-6 p-6">
        <RavnerWeb.DS.panel_title>DNS</RavnerWeb.DS.panel_title>

        <div :if={@domain.domain_metadata.ip_v4 != []} class="mt-5">
          <p class="form-label">IPv4</p>
          <div class="mt-2 flex flex-wrap gap-2">
            <RavnerWeb.DS.tag :for={ip <- @domain.domain_metadata.ip_v4}>{ip}</RavnerWeb.DS.tag>
          </div>
        </div>

        <div :if={@domain.domain_metadata.ip_v6 != []} class="mt-5">
          <p class="form-label">IPv6</p>
          <div class="mt-2 flex flex-wrap gap-2">
            <RavnerWeb.DS.tag :for={ip <- @domain.domain_metadata.ip_v6}>{ip}</RavnerWeb.DS.tag>
          </div>
        </div>

        <div :if={@domain.dns_records != []} class="mt-5">
          <p class="form-label">Records</p>
          <ul class="mt-2 divide-y divide-(--border)">
            <li :for={rec <- @domain.dns_records} class="flex items-center gap-3 py-2 text-sm">
              <RavnerWeb.DS.tag>{rec.type}</RavnerWeb.DS.tag>
              <span class="truncate">{rec.value}</span>
              <span class="ml-auto text-xs text-(--muted)">TTL {rec.ttl}</span>
            </li>
          </ul>
        </div>

        <p :if={@domain.domain_metadata.dns_scanned_at} class="mt-5 text-xs text-(--muted)">
          Scanned {DateTime.to_iso8601(@domain.domain_metadata.dns_scanned_at)}
        </p>
      </RavnerWeb.DS.card>
    <% end %>

    <%= if infrastructure_metadata?(@domain) && !match?({:external_redirect, _}, @domain_class) do %>
      <RavnerWeb.DS.card class="mt-6 p-6">
        <RavnerWeb.DS.panel_title>Infrastructure</RavnerWeb.DS.panel_title>

        <div class="mt-5 grid grid-cols-2 gap-6 text-sm">
          <RavnerWeb.DS.fact label="Hosting">
            <span :if={@domain.domain_metadata.hosting_platform}>
              {@domain.domain_metadata.hosting_platform}
            </span>
            <span :if={!@domain.domain_metadata.hosting_platform} class="text-(--muted)">—</span>
          </RavnerWeb.DS.fact>
          <RavnerWeb.DS.fact label="ASN">
            <%= if @domain.domain_metadata.asn_org || @domain.domain_metadata.asn_number do %>
              <span :if={@domain.domain_metadata.asn_number} class="font-mono text-xs text-(--muted)">
                {@domain.domain_metadata.asn_number}
              </span>
              {@domain.domain_metadata.asn_org}
            <% else %>
              <span class="text-(--muted)">—</span>
            <% end %>
          </RavnerWeb.DS.fact>
        </div>

        <div :if={populated?(@domain.domain_metadata.tech_stack)} class="mt-5">
          <p class="form-label">Tech stack</p>
          <div class="mt-2 flex flex-wrap gap-2">
            <RavnerWeb.DS.tag :for={tech <- @domain.domain_metadata.tech_stack}>
              {tech}
            </RavnerWeb.DS.tag>
          </div>
        </div>

        <div :if={populated?(@domain.tech_evidence)} class="mt-6 border-t border-(--border) pt-5">
          <p class="text-sm font-semibold text-(--text-strong)">Tech evidence</p>
          <ul class="mt-3 flex flex-col gap-2 text-sm">
            <li
              :for={item <- Enum.take(@domain.tech_evidence, 12)}
              class="flex items-center justify-between gap-3"
            >
              <span class="flex min-w-0 items-center gap-2">
                <span class="truncate text-(--text-strong)">{item.name}</span>
                <RavnerWeb.DS.tag :if={item.version}>v{item.version}</RavnerWeb.DS.tag>
              </span>
              <RavnerWeb.DS.status_badge tone={
                if item.source && String.contains?(item.source, "implied"),
                  do: :warning,
                  else: :neutral
              }>
                {evidence_source(item.source)}
              </RavnerWeb.DS.status_badge>
            </li>
          </ul>
        </div>

        <div :if={populated?(@domain.discovered_urls)} class="mt-6 border-t border-(--border) pt-5">
          <p class="text-sm font-semibold text-(--text-strong)">
            Crawled URLs
            <span class="font-normal text-(--muted)">({length(@domain.discovered_urls)})</span>
          </p>
          <ul class="mt-3 flex flex-col gap-1.5 text-sm">
            <li :for={item <- Enum.take(@domain.discovered_urls, 10)}>
              <a
                href={item.url}
                target="_blank"
                rel="noreferrer"
                class="inline-flex max-w-full items-center gap-2 hover:underline"
              >
                <span class="truncate">{item.url}</span>
                <.icon name="hero-arrow-top-right-on-square" class="size-3 shrink-0 text-(--muted)" />
              </a>
            </li>
          </ul>
        </div>

        <div
          :if={populated?(@domain.domain_metadata.js_assets)}
          class="mt-6 border-t border-(--border) pt-5"
        >
          <p class="text-sm font-semibold text-(--text-strong)">
            JavaScript assets
            <span class="font-normal text-(--muted)">
              ({length(@domain.domain_metadata.js_assets)})
            </span>
          </p>
          <ul class="mt-3 flex flex-col gap-1.5 text-sm">
            <li :for={url <- Enum.take(@domain.domain_metadata.js_assets, 8)}>
              <a
                href={url}
                target="_blank"
                rel="noreferrer"
                class="inline-flex max-w-full items-center gap-2 hover:underline"
              >
                <span class="truncate">{url}</span>
                <.icon name="hero-arrow-top-right-on-square" class="size-3 shrink-0 text-(--muted)" />
              </a>
            </li>
          </ul>
        </div>

        <div
          :if={populated?(@domain.domain_metadata.deep_scan_errors)}
          class="mt-6 border-t border-(--border) pt-5"
        >
          <p class="text-sm font-semibold text-(--text-strong)">Tool warnings</p>
          <ul class="mt-3 flex flex-col gap-1 text-sm text-(--warning)">
            <li :for={warning <- @domain.domain_metadata.deep_scan_errors}>{warning}</li>
          </ul>
        </div>

        <div :if={populated?(@domain.domain_metadata.open_ports)} class="mt-6">
          <p class="form-label">Open ports</p>
          <div class="mt-2 flex flex-wrap gap-1.5">
            <RavnerWeb.DS.tag :for={port <- @domain.domain_metadata.open_ports}>
              {port}
            </RavnerWeb.DS.tag>
          </div>
        </div>

        <p :if={@domain.domain_metadata.deep_tech_scanned_at} class="mt-5 text-xs text-(--muted)">
          Deep scanned {DateTime.to_iso8601(@domain.domain_metadata.deep_tech_scanned_at)}
        </p>
      </RavnerWeb.DS.card>
    <% end %>

    <.live_component
      module={RavnerWeb.DomainLive.VcsPanel}
      id="domain-vcs-panel"
      domain={@domain}
      domain_repos={@domain_repos}
      primary_repo={@primary_repo}
      project_repos={@project_repos}
      can_manage?={@can_manage?}
      can_scan?={@can_scan?}
      current_scope={@current_scope}
    />

    <%= if @domain.domain_metadata && (@domain.domain_metadata.registrar || @domain.domain_metadata.registration_date || @domain.domain_metadata.expiration_date) do %>
      <% days_remaining =
        @domain.domain_metadata.expiration_date &&
          DateTime.diff(@domain.domain_metadata.expiration_date, DateTime.utc_now(), :day) %>
      <% expired = days_remaining != nil && days_remaining < 0 %>
      <% expiring_soon = days_remaining != nil && days_remaining <= 14 && !expired %>
      <RavnerWeb.DS.card class="mt-6 p-6">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <RavnerWeb.DS.panel_title>Registration</RavnerWeb.DS.panel_title>
          <RavnerWeb.DS.status_badge
            :if={@domain.domain_metadata.expiration_date}
            tone={
              cond do
                expired -> :danger
                expiring_soon -> :warning
                true -> :success
              end
            }
          >
            {if expired, do: "Expired", else: "#{days_remaining} days left"}
          </RavnerWeb.DS.status_badge>
        </div>

        <div class="mt-5 grid grid-cols-2 gap-6 text-sm">
          <RavnerWeb.DS.fact label="Registrar">
            <span :if={@domain.domain_metadata.registrar}>{@domain.domain_metadata.registrar}</span>
            <span :if={!@domain.domain_metadata.registrar} class="text-(--muted)">—</span>
          </RavnerWeb.DS.fact>
          <RavnerWeb.DS.fact label="Registrant">
            <span :if={@domain.domain_metadata.registrant_org}>
              {@domain.domain_metadata.registrant_org}
            </span>
            <span :if={!@domain.domain_metadata.registrant_org} class="text-(--muted)">—</span>
          </RavnerWeb.DS.fact>
          <RavnerWeb.DS.fact label="Registered">
            <span :if={@domain.domain_metadata.registration_date} class="font-mono text-xs">
              {DateTime.to_iso8601(@domain.domain_metadata.registration_date)}
            </span>
            <span :if={!@domain.domain_metadata.registration_date} class="text-(--muted)">—</span>
          </RavnerWeb.DS.fact>
          <RavnerWeb.DS.fact label="Expires">
            <span :if={@domain.domain_metadata.expiration_date} class="font-mono text-xs">
              {DateTime.to_iso8601(@domain.domain_metadata.expiration_date)}
            </span>
            <span :if={!@domain.domain_metadata.expiration_date} class="text-(--muted)">—</span>
          </RavnerWeb.DS.fact>
        </div>

        <div
          :if={@domain.domain_metadata.contacts && map_size(@domain.domain_metadata.contacts) > 0}
          class="mt-6 border-t border-(--border) pt-5"
        >
          <p class="text-sm font-semibold text-(--text-strong)">Contacts</p>
          <div class="mt-3 grid gap-4 sm:grid-cols-2">
            <RavnerWeb.DS.fact
              :for={{role, contact} <- @domain.domain_metadata.contacts}
              label={String.capitalize(role)}
            >
              <p :if={contact["name"]}>{contact["name"]}</p>
              <p :if={contact["email"]} class="text-(--muted)">{contact["email"]}</p>
              <p :if={contact["phone"]} class="text-(--muted)">{contact["phone"]}</p>
              <p
                :if={!contact["name"] && !contact["email"] && !contact["phone"]}
                class="text-(--muted)"
              >
                —
              </p>
            </RavnerWeb.DS.fact>
          </div>
        </div>

        <p :if={@domain.domain_metadata.rdap_scanned_at} class="mt-5 text-xs text-(--muted)">
          Scanned {DateTime.to_iso8601(@domain.domain_metadata.rdap_scanned_at)}
        </p>
      </RavnerWeb.DS.card>
    <% end %>
    """
  end

  defp infrastructure_metadata?(domain) do
    metadata = domain.domain_metadata

    (metadata &&
       (metadata.hosting_platform || metadata.asn_org ||
          populated?(metadata.tech_stack) ||
          populated?(metadata.js_assets) ||
          populated?(metadata.open_ports))) ||
      populated?(domain.tech_evidence) ||
      populated?(domain.discovered_urls)
  end

  defp populated?(value), do: is_list(value) && value != []

  defp posture_label(score, grade) when is_nil(score) or grade == "N/A", do: "Pending scans"
  defp posture_label(score, _grade) when score >= 90, do: "Excellent posture"
  defp posture_label(score, _grade) when score >= 80, do: "Good posture, minor deductions"
  defp posture_label(score, _grade) when score >= 65, do: "Moderate risk exposure"
  defp posture_label(score, _grade) when score >= 50, do: "High risk exposure"
  defp posture_label(_score, _grade), do: "Critical risk exposure"

  defp deduction_points(deductions, key) do
    Map.get(deductions, key) || Map.get(deductions, String.to_atom(key)) || 0
  end

  defp deduction_value(nil, _deductions, _key, _clean), do: "Pending"

  defp deduction_value(_score, deductions, key, clean) do
    case deduction_points(deductions, key) do
      0 -> clean
      pts -> "-#{pts} pts"
    end
  end

  defp deduction_note(nil), do: "Pending scan"
  defp deduction_note(_score), do: "Points deducted"

  defp evidence_source(nil), do: "direct"
  defp evidence_source("wappalyzer:" <> _), do: "direct"
  defp evidence_source(source), do: source
end
