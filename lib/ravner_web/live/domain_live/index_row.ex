defmodule RavnerWeb.DomainLive.IndexRow do
  @moduledoc """
  Functional component rendering a single domain row (and its expandable subdomains)
  inside the `@streams.domains` list on `RavnerWeb.DomainLive.Index`.
  """
  use RavnerWeb, :html

  import RavnerWeb.DomainComponents,
    only: [
      lifecycle_dot_class: 1,
      lifecycle_dot_class: 2,
      technical_status_indicator: 1,
      row_checkbox: 1
    ]

  import RavnerWeb.DomainLive.IndexFilters, only: [lifecycle_options: 0]

  attr :dom_id, :string, required: true
  attr :domain, :map, required: true
  attr :current_scope, :any, default: nil
  attr :selected_ids, :any, required: true
  attr :scanning_ids, :any, required: true
  attr :expanded_domains, :any, required: true
  attr :lifecycle_menu_open, :any, default: nil
  attr :technology_filter, :list, default: []
  attr :a11y_violations, :map, required: true
  attr :lighthouse_scores, :map, required: true

  def domain_index_row(assigns) do
    can_scan? =
      Ravner.Accounts.ScopeResolver.can_scan_domain?(assigns.current_scope, assigns.domain)

    can_manage? =
      Ravner.Accounts.ScopeResolver.can_manage_domain?(assigns.current_scope, assigns.domain)

    scannable? = Ravner.Domains.Domain.scannable?(assigns.domain)
    has_subdomains? = is_list(assigns.domain.subdomains) and assigns.domain.subdomains != []
    expanded? = MapSet.member?(assigns.expanded_domains, "#{assigns.domain.id}")

    {visible_techs, extra_tech_count} =
      select_row_technologies(assigns.domain.domain_metadata, assigns.technology_filter)

    brand_label = loaded_label(assigns.domain.brand, [:display_name, :name])
    org_label = loaded_label(assigns.domain.organization, [:name])
    project_label = loaded_label(assigns.domain.project, [:name])

    assigns =
      assigns
      |> assign(:brand_label, brand_label)
      |> assign(:org_label, org_label)
      |> assign(:project_label, project_label)
      |> assign(:can_scan?, can_scan?)
      |> assign(:can_manage?, can_manage?)
      |> assign(:scannable?, scannable?)
      |> assign(:has_subdomains?, has_subdomains?)
      |> assign(:expanded?, expanded?)
      |> assign(:visible_techs, visible_techs)
      |> assign(:extra_tech_count, extra_tech_count)

    ~H"""
    <% selected = MapSet.member?(@selected_ids, "#{@domain.id}") %>
    <% scanning = MapSet.member?(@scanning_ids, "#{@domain.id}") %>
    <div
      id={@dom_id}
      class={[
        selected && "bg-neutral-50",
        scanning && "opacity-50"
      ]}
    >
      <div
        class={[
          "group flex items-start gap-4 px-5 py-4 transition-colors hover:bg-(--surface-raised)",
          selected && "bg-(--accent-soft) hover:bg-(--accent-soft)",
          @has_subdomains? && "cursor-pointer"
        ]}
        phx-click={@has_subdomains? && "toggle_expand"}
        phx-value-id={@domain.id}
      >
        <div class="flex items-center gap-3 pt-0.5 shrink-0">
          <span phx-click="toggle_select" phx-value-id={@domain.id} phx-stop>
            <.row_checkbox
              id={@domain.id}
              selected={selected}
              has_selection={MapSet.size(@selected_ids) > 0}
            />
          </span>

          <div class="relative" id={"lifecycle-menu-#{@domain.id}"}>
            <button
              phx-click={@can_manage? && "open_lifecycle_menu"}
              phx-value-id={@domain.id}
              phx-stop
              disabled={!@can_manage?}
              class={[
                "transition-transform",
                @can_manage? && "hover:scale-125 cursor-pointer",
                !@can_manage? && "cursor-not-allowed opacity-80",
                lifecycle_dot_class(@domain.lifecycle_state)
              ]}
              title={@domain.lifecycle_state |> Atom.to_string() |> String.replace("_", " ")}
            >
            </button>
            <%= if @lifecycle_menu_open == "#{@domain.id}" && @can_manage? do %>
              <div
                class="absolute left-0 top-5 z-50 card-line min-w-[160px] py-1"
                phx-click-away="close_lifecycle_menu"
              >
                <%= for {state, label, _color} <- lifecycle_options() do %>
                  <button
                    phx-click="set_lifecycle"
                    phx-value-id={@domain.id}
                    phx-value-state={state}
                    class={[
                      "w-full flex items-center gap-2 px-3 py-1.5 text-xs text-left hover:bg-(--surface-muted) transition-colors",
                      @domain.lifecycle_state == state && "font-medium text-(--text-strong)"
                    ]}
                  >
                    <span class={lifecycle_dot_class(state, :sm)}></span>
                    {label}
                  </button>
                <% end %>
              </div>
            <% end %>
          </div>
        </div>

        <div class="min-w-0 flex-1">
          <div class="flex flex-wrap items-center gap-x-2.5 gap-y-1">
            <.link
              navigate={~p"/domains/#{@domain.id}"}
              class="text-base font-medium text-(--text-strong) hover:text-(--accent-hover) hover:underline underline-offset-4 truncate"
              phx-stop
            >
              {@domain.name}
            </.link>
            <.technical_status_indicator
              status={@domain.technical_status}
              variant={:icon}
              class="shrink-0"
            />
            <span
              :if={@has_subdomains?}
              class="inline-flex items-center gap-1 text-xs text-(--muted) shrink-0"
              title="Click row to expand subdomains"
            >
              <.icon
                name={if @expanded?, do: "hero-chevron-down", else: "hero-chevron-right"}
                class="size-3"
              />
              {length(@domain.subdomains)} subdomains
            </span>
          </div>

          <div class="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-(--muted)">
            <span
              :if={@brand_label}
              class="inline-flex items-center gap-1.5 text-(--text) font-medium"
            >
              <.icon name="hero-bookmark" class="size-3.5 text-(--accent)" />
              {@brand_label}
            </span>
            <span :if={!@brand_label} class="italic">No brand assigned</span>
            <span :if={@org_label} class="inline-flex items-center gap-1.5">
              <.icon name="hero-building-office-2" class="size-3.5" />
              {@org_label}
            </span>
            <span :if={@project_label} class="inline-flex items-center gap-1.5">
              <.icon name="hero-folder" class="size-3.5" />
              {@project_label}
            </span>
          </div>

          <div
            :if={@visible_techs != []}
            class="mt-2 flex flex-wrap items-center gap-1.5"
            data-row-techs
          >
            <%= for {tech, matched?} <- @visible_techs do %>
              <button
                type="button"
                phx-click="toggle_facet"
                phx-value-type="technology"
                phx-value-id={tech}
                phx-stop
                title={"Filter by #{tech}"}
                class={[
                  "inline-flex items-center rounded-md border px-2 py-0.5 text-xs transition-colors cursor-pointer max-w-[160px] truncate",
                  matched? && "border-(--info) bg-(--info-soft) text-(--info)",
                  !matched? &&
                    "border-(--border) text-(--muted) hover:border-(--border-strong) hover:text-(--text)"
                ]}
              >
                {tech}
              </button>
            <% end %>
            <span
              :if={@extra_tech_count > 0}
              class="text-xs text-(--muted) px-1"
              title={"#{@extra_tech_count} more detected technologies"}
            >
              +{@extra_tech_count} more
            </span>
          </div>
        </div>

        <div class="hidden md:flex flex-col items-end gap-1.5 shrink-0 text-xs">
          <%= if meta = @domain.domain_metadata do %>
            <div class="flex items-center gap-2">
              <%= cond do %>
                <% meta.final_url &&
                     (meta.http_status in [301, 302, 303, 307, 308] ||
                        external_redirect?(@domain.name, meta.final_url)) -> %>
                  <% target = URI.parse(meta.final_url).host || meta.final_url %>
                  <RavnerWeb.DS.status_badge tone={:warning}>
                    {meta.http_status} → {target}
                  </RavnerWeb.DS.status_badge>
                <% meta.http_status == 200 -> %>
                  <RavnerWeb.DS.status_badge tone={:success}>
                    200 · {landing_label(@domain, meta)}
                  </RavnerWeb.DS.status_badge>
                <% meta.http_status && meta.http_status > 0 -> %>
                  <RavnerWeb.DS.status_badge tone={:danger}>
                    HTTP {meta.http_status}
                  </RavnerWeb.DS.status_badge>
                <% meta.http_scanned_at != nil -> %>
                  <RavnerWeb.DS.status_badge tone={:danger}>
                    Unreachable
                  </RavnerWeb.DS.status_badge>
                <% true -> %>
                  <RavnerWeb.DS.status_badge tone={:neutral}>Not scanned</RavnerWeb.DS.status_badge>
              <% end %>

              <%= if meta.risk_grade && meta.risk_grade != "N/A" && is_integer(meta.risk_score) do %>
                <span
                  class={[
                    "inline-flex items-center gap-1.5 rounded-md border px-2 py-0.5 font-medium shrink-0",
                    Ravner.Governance.RiskScore.badge_classes(meta.risk_grade)
                  ]}
                  title={"Cyber risk posture: #{meta.risk_score}/100"}
                >
                  <.icon name="hero-shield-check" class="size-3.5" />
                  {meta.risk_grade} · {meta.risk_score}
                </span>
              <% end %>
            </div>

            <div class="flex items-center gap-3 text-(--muted)">
              <span :if={meta.ip_v4 && meta.ip_v4 != []} class="hidden xl:inline font-mono">
                {List.first(meta.ip_v4)}
              </span>

              <%= if meta.ssl_valid_until do %>
                <% expiring_soon =
                  meta.ssl_days_remaining != nil && meta.ssl_days_remaining <= 14 %>
                <% expired = meta.ssl_days_remaining != nil && meta.ssl_days_remaining < 0 %>
                <span
                  class={[
                    "inline-flex items-center gap-1 whitespace-nowrap",
                    expired && "text-(--danger) font-medium",
                    expiring_soon && !expired && "text-(--warning) font-medium"
                  ]}
                  title={"SSL expires on #{Calendar.strftime(meta.ssl_valid_until, "%d-%m-%Y")}"}
                >
                  <.icon
                    name={
                      if expired or expiring_soon,
                        do: "hero-shield-exclamation",
                        else: "hero-shield-check"
                    }
                    class="size-3.5"
                  /> SSL {Calendar.strftime(meta.ssl_valid_until, "%d %b %Y")}
                </span>
              <% end %>

              <span :if={meta.scanned_at} class="whitespace-nowrap">
                {Ravner.Formatting.time_ago(meta.scanned_at)}
              </span>
            </div>
          <% else %>
            <span class="text-(--muted) italic">Never scanned</span>
          <% end %>

          <%!-- Health checks: compact, labelled, token-coloured --%>
          <div class="flex items-center gap-1.5">
            <%= case Map.get(@a11y_violations, @domain.id) do %>
              <% nil -> %>
              <% 0 -> %>
                <RavnerWeb.DS.status_badge tone={:success}>
                  <span title="EAA compliant">A11y OK</span>
                </RavnerWeb.DS.status_badge>
              <% count -> %>
                <RavnerWeb.DS.status_badge tone={:danger}>
                  <span title={"#{count} WCAG violations"}>A11y {count}</span>
                </RavnerWeb.DS.status_badge>
            <% end %>

            <%= case Map.get(@lighthouse_scores, @domain.id) do %>
              <% nil -> %>
              <% score when score >= 90 -> %>
                <RavnerWeb.DS.status_badge tone={:success}>
                  <span title={"Lighthouse performance #{score}/100"}>Perf {score}</span>
                </RavnerWeb.DS.status_badge>
              <% score when score >= 50 -> %>
                <RavnerWeb.DS.status_badge tone={:warning}>
                  <span title={"Lighthouse performance #{score}/100"}>Perf {score}</span>
                </RavnerWeb.DS.status_badge>
              <% score -> %>
                <RavnerWeb.DS.status_badge tone={:danger}>
                  <span title={"Lighthouse performance #{score}/100"}>Perf {score}</span>
                </RavnerWeb.DS.status_badge>
            <% end %>

            <%= if @domain.domain_metadata && @domain.domain_metadata.heartbeat_interval_minutes do %>
              <% hb = @domain.domain_metadata %>
              <% stale =
                hb.last_heartbeat_at &&
                  DateTime.diff(DateTime.utc_now(), hb.last_heartbeat_at, :minute) >
                    hb.heartbeat_interval_minutes * 3 %>
              <RavnerWeb.DS.status_badge tone={
                cond do
                  stale -> :neutral
                  hb.is_up -> :success
                  true -> :danger
                end
              }>
                <span title={"Heartbeat every #{hb.heartbeat_interval_minutes} min"}>
                  {cond do
                    stale -> "Stale"
                    hb.is_up -> "Up"
                    true -> "Down"
                  end}
                </span>
              </RavnerWeb.DS.status_badge>
            <% end %>
          </div>
        </div>

        <div
          :if={not selected}
          class="flex items-center gap-1 shrink-0 opacity-0 group-hover:opacity-100 focus-within:opacity-100 transition-opacity"
        >
          <a
            href={open_url(@domain, @domain.domain_metadata)}
            target="_blank"
            rel="noopener noreferrer"
            phx-stop
            class="inline-flex items-center justify-center size-8 rounded-md text-(--muted) hover:text-(--text-strong) hover:bg-(--surface-muted) transition-colors"
            title="Open in new window"
            aria-label="Open in new window"
          >
            <.icon name="hero-arrow-top-right-on-square" class="size-4" />
          </a>
          <button
            phx-click="quick_scan"
            phx-value-id={@domain.id}
            phx-stop
            disabled={scanning || !@can_scan? || !@scannable?}
            class="inline-flex items-center justify-center size-8 rounded-md text-(--muted) hover:text-(--text-strong) hover:bg-(--surface-muted) transition-colors disabled:opacity-40 disabled:cursor-not-allowed"
            title={
              cond do
                scanning -> "Scanning..."
                !@can_scan? -> "Insufficient permissions"
                !@scannable? -> "Scanning disabled for #{@domain.lifecycle_state} domains"
                true -> "Quick scan"
              end
            }
            aria-label="Quick scan"
          >
            <.icon name="hero-arrow-path" class={["size-4", scanning && "animate-spin"]} />
          </button>
          <button
            phx-click="delete"
            phx-value-id={@domain.id}
            data-confirm="Delete this domain?"
            disabled={!@can_manage?}
            title={if !@can_manage?, do: "Insufficient permissions", else: "Delete domain"}
            class="inline-flex items-center justify-center size-8 rounded-md text-(--muted) hover:text-(--danger) hover:bg-(--danger-soft) transition-colors disabled:opacity-40 disabled:cursor-not-allowed"
            phx-stop
            aria-label="Delete domain"
          >
            <.icon name="hero-trash" class="size-4" />
          </button>
        </div>
      </div>

      <%!-- Subdomains --%>
      <%= if MapSet.member?(@expanded_domains, "#{@domain.id}") && @domain.subdomains != [] do %>
        <div class="bg-neutral-50 border-t border-neutral-100 divide-y divide-neutral-100 dark:bg-neutral-800/50 dark:border-neutral-700 dark:divide-neutral-700">
          <%= for sub <- @domain.subdomains do %>
            <% sub_scanning = MapSet.member?(@scanning_ids, "#{sub.id}") %>
            <div class={[
              "flex items-center justify-between py-3 px-6 pl-12 hover:bg-neutral-100 transition-colors dark:hover:bg-neutral-700",
              sub_scanning && "opacity-50"
            ]}>
              <div class="flex items-center gap-3">
                <div class="relative" id={"lifecycle-menu-#{sub.id}"}>
                  <button
                    phx-click="open_lifecycle_menu"
                    phx-value-id={sub.id}
                    phx-stop
                    class={[
                      "transition-transform hover:scale-125 cursor-pointer",
                      lifecycle_dot_class(sub.lifecycle_state, :sm)
                    ]}
                    title={sub.lifecycle_state}
                  >
                  </button>
                  <%= if @lifecycle_menu_open == "#{sub.id}" do %>
                    <div
                      class="absolute left-0 top-5 z-50 bg-(--surface) border border-neutral-200 rounded-lg shadow-lg py-1 min-w-[160px]"
                      phx-click-away="close_lifecycle_menu"
                    >
                      <%= for {state, label, _color} <- lifecycle_options() do %>
                        <button
                          phx-click="set_lifecycle"
                          phx-value-id={sub.id}
                          phx-value-state={state}
                          class={[
                            "w-full flex items-center gap-2 px-3 py-1.5 text-xs text-left hover:bg-neutral-50 transition-colors dark:hover:bg-neutral-700",
                            sub.lifecycle_state == state && "font-medium"
                          ]}
                        >
                          <span class={lifecycle_dot_class(state, :sm)}></span>
                          {label}
                        </button>
                      <% end %>
                    </div>
                  <% end %>
                </div>
                <.technical_status_indicator
                  status={sub.technical_status}
                  variant={:icon}
                  class="size-5 shrink-0"
                />
                <.link
                  navigate={~p"/domains/#{sub.id}"}
                  class="text-sm font-normal hover:underline"
                >
                  {sub.name}
                </.link>
              </div>
              <div class="flex items-center gap-4 text-xs font-normal text-neutral-500 shrink-0">
                <%= if sub_meta = sub.domain_metadata do %>
                  <%!-- HTTP status / redirect --%>
                  <%= cond do %>
                    <% sub_meta.final_url &&
                         (sub_meta.http_status in [301, 302, 303, 307, 308] ||
                            external_redirect?(sub.name, sub_meta.final_url)) -> %>
                      <% target =
                        URI.parse(sub_meta.final_url).host || sub_meta.final_url %>
                      <span class="flex items-center gap-1 text-(--warning)">
                        <span class="font-normal">{sub_meta.http_status}</span>
                        <.icon name="hero-arrow-right" class="w-3 h-3" />
                        <a
                          href={sub_meta.final_url}
                          target="_blank"
                          rel="noopener noreferrer"
                          phx-stop
                          class="max-w-[100px] truncate hover:underline"
                        >
                          {target}
                        </a>
                      </span>
                    <% sub_meta.http_status == 200 -> %>
                      <span class="flex items-center gap-1 text-(--success)">
                        <span class="font-normal">200</span>
                        <.icon name="hero-arrow-right" class="w-3 h-3" />
                        <a
                          href={open_url(sub, sub_meta)}
                          target="_blank"
                          rel="noopener noreferrer"
                          phx-stop
                          class="max-w-[100px] truncate hover:underline"
                        >
                          {landing_label(sub, sub_meta)}
                        </a>
                      </span>
                    <% sub_meta.http_status && sub_meta.http_status > 0 -> %>
                      <span class="text-(--danger) font-normal">
                        {sub_meta.http_status}
                      </span>
                    <% sub_meta.http_scanned_at != nil -> %>
                      <span
                        class="text-(--danger) font-normal"
                        title="Unreachable or scan failed"
                      >
                        ERR
                      </span>
                    <% true -> %>
                      <span class="text-neutral-400 dark:text-neutral-300">–</span>
                  <% end %>

                  <%!-- IP --%>
                  <%= if sub_meta.ip_v4 && sub_meta.ip_v4 != [] do %>
                    <span
                      class="hidden xl:inline text-neutral-400 font-mono text-3xs tracking-tighter"
                      title={Enum.join(sub_meta.ip_v4, ", ")}
                    >
                      {List.first(sub_meta.ip_v4)}
                    </span>
                  <% end %>

                  <%!-- SSL --%>
                  <%= if sub_meta.ssl_valid_until do %>
                    <% expiring_soon =
                      sub_meta.ssl_days_remaining != nil &&
                        sub_meta.ssl_days_remaining <= 14 %>
                    <% expired =
                      sub_meta.ssl_days_remaining != nil &&
                        sub_meta.ssl_days_remaining < 0 %>
                    <span
                      class={[
                        "flex items-center gap-1.5 shrink-0",
                        expired && "text-(--danger) font-medium",
                        expiring_soon && !expired && "text-(--warning) font-medium",
                        !expiring_soon && "text-neutral-400"
                      ]}
                      title={"SSL expires on #{Calendar.strftime(sub_meta.ssl_valid_until, "%d-%m-%Y")}"}
                    >
                      <.icon
                        name={
                          if expired or expiring_soon,
                            do: "hero-shield-exclamation",
                            else: "hero-shield-check"
                        }
                        class="w-3 h-3"
                      />
                      <span class="text-3xs whitespace-nowrap">
                        {Calendar.strftime(sub_meta.ssl_valid_until, "%d-%m-%Y")}
                      </span>
                    </span>
                  <% end %>

                  <%!-- Last scanned --%>
                  <%= if sub_meta.scanned_at do %>
                    <span class="hidden 2xl:inline text-neutral-400 dark:text-neutral-300 text-3xs">
                      {Ravner.Formatting.time_ago(sub_meta.scanned_at)}
                    </span>
                  <% end %>
                <% else %>
                  <span class="text-neutral-400 dark:text-neutral-300 italic text-3xs">
                    never scanned
                  </span>
                <% end %>

                <a
                  href={open_url(sub, sub.domain_metadata)}
                  target="_blank"
                  rel="noopener noreferrer"
                  phx-stop
                  class="text-neutral-400 hover:text-neutral-700 transition-colors"
                  title="Open in new window"
                >
                  <.icon name="hero-arrow-top-right-on-square" class="w-3 h-3" />
                </a>
                <% sub_scannable? = Ravner.Domains.Domain.scannable?(sub) %>
                <button
                  phx-click="quick_scan"
                  phx-value-id={sub.id}
                  phx-stop
                  disabled={sub_scanning || !@can_scan? || !sub_scannable?}
                  class="text-neutral-400 hover:text-neutral-700 transition-colors disabled:opacity-40 disabled:cursor-not-allowed"
                  title={
                    cond do
                      sub_scanning -> "Scanning..."
                      !@can_scan? -> "Insufficient permissions"
                      !sub_scannable? -> "Scanning disabled for #{sub.lifecycle_state} subdomains"
                      true -> "Quick scan"
                    end
                  }
                >
                  <.icon
                    name="hero-arrow-path"
                    class={["w-3 h-3", sub_scanning && "animate-spin"]}
                  />
                </button>
              </div>
            </div>
          <% end %>
        </div>
      <% end %>
    </div>
    """
  end

  defp loaded_label(%{} = record, fields) when not is_struct(record, Ash.NotLoaded) do
    Enum.find_value(fields, fn f ->
      case Map.get(record, f) do
        v when is_binary(v) and v != "" -> v
        _ -> nil
      end
    end)
  end

  defp loaded_label(_, _), do: nil

  defp external_redirect?(domain_name, final_url),
    do: Ravner.Scans.external_redirect?(domain_name, final_url)

  defp open_url(domain, nil), do: preferred_domain_url(domain, nil)
  defp open_url(domain, metadata), do: preferred_domain_url(domain, metadata.final_url)

  defp preferred_domain_url(_domain, url) when is_binary(url) and url != "", do: url

  defp preferred_domain_url(%{url: url}, _fallback) when is_binary(url) and url != "" do
    normalize_url(url)
  end

  defp preferred_domain_url(%{name: name}, _fallback), do: "https://#{name}"

  defp normalize_url(url) do
    if String.starts_with?(url, ["http://", "https://"]), do: url, else: "https://#{url}"
  end

  defp url_host(url) when is_binary(url) do
    case URI.parse(url) do
      %{host: host} when is_binary(host) -> String.replace_leading(host, "www.", "")
      _ -> url
    end
  end

  defp landing_label(domain, nil), do: domain.name

  defp landing_label(domain, metadata),
    do: metadata.final_url |> Kernel.||(open_url(domain, metadata)) |> url_host()

  defp select_row_technologies(%{tech_stack: stack}, active_filters)
       when is_list(stack) and stack != [] do
    cleaned =
      stack
      |> Enum.filter(&(is_binary(&1) and String.trim(&1) != "" and String.length(&1) <= 45))
      |> Enum.uniq()

    {matched, rest} =
      Enum.split_with(cleaned, &tech_matches_any_filter?(&1, active_filters))

    ordered =
      Enum.map(matched, &{&1, true}) ++ Enum.map(rest, &{&1, false})

    visible = Enum.take(ordered, 4)
    extra = max(length(ordered) - 4, 0)
    {visible, extra}
  end

  defp select_row_technologies(_, _), do: {[], 0}

  defp tech_matches_any_filter?(_tech, []), do: false

  defp tech_matches_any_filter?(tech, filters) do
    Enum.any?(filters, fn f ->
      tech == f or
        String.starts_with?(tech, "#{f}/") or
        String.starts_with?(tech, "#{f} ") or
        String.starts_with?(tech, "#{f}:")
    end)
  end
end
