defmodule RavnerWeb.DomainLive.IndexFilters do
  @moduledoc """
  Filter bar for `RavnerWeb.DomainLive.Index`: one popover per facet, server-side counts, zero-count toggle.
  """
  use RavnerWeb, :html

  import RavnerWeb.DomainComponents,
    only: [
      technical_status_indicator: 1,
      technical_status_options: 0,
      facet_item: 1
    ]

  @doc """
  Returns the lifecycle filter options used in the sidebar and row menus.
  """
  @spec lifecycle_options() :: [{atom(), String.t(), String.t()}]
  def lifecycle_options do
    [
      {:priority, "Priority", "bg-(--accent-action)"},
      {:active, "Active", "bg-(--success)"},
      {:under_review, "Under review", "bg-(--warning)"},
      {:placeholder, "Placeholder", "bg-(--muted)"},
      {:deprecated, "Deprecated", "bg-(--warning)"},
      {:decommissioned, "Decommissioned", "bg-(--danger)"},
      {:abandoned, "Abandoned", "bg-(--border-strong)"}
    ]
  end

  attr :total, :integer, required: true
  attr :search, :string, required: true
  attr :lifecycle_filter, :list, required: true
  attr :technical_status_filter, :list, required: true
  attr :brand_filter, :list, required: true
  attr :org_filter, :list, required: true
  attr :project_filter, :list, required: true
  attr :technology_filter, :list, required: true
  attr :tech_search, :string, default: ""
  attr :tech_sort, :string, default: "count"
  attr :include_subdomains, :boolean, required: true
  attr :show_empty_facets, :boolean, required: true
  attr :monitored_only, :boolean, required: true
  attr :show_archived, :boolean, required: true
  attr :hide_placeholders, :boolean, required: true
  attr :expanded_facets, :any, required: true
  attr :facets, :map, required: true

  def domain_facets_sidebar(assigns) do
    ~H"""
    <div id="domain-filter-bar" phx-hook=".FilterPopovers" class="flex flex-wrap items-center gap-2">
      <details id="filter-brand" data-popover class="group relative">
        <summary class="btn-line btn-sm list-none cursor-pointer gap-2 [&::-webkit-details-marker]:hidden">
          Brand
          <span
            :if={length(@brand_filter) > 0}
            class="rounded-md bg-(--accent-soft) px-1.5 text-xs text-(--text-strong) tabular-nums"
          >
            {length(@brand_filter)}
          </span>
          <.icon name="hero-chevron-down" class="size-3 transition-transform group-open:rotate-180" />
        </summary>
        <div class="absolute left-0 top-full z-40 mt-2 w-80 max-h-[28rem] overflow-y-auto card-line p-3">
          <input
            type="search"
            placeholder="Search brands…"
            aria-label="Search brands"
            class="input-line-sm mb-2 w-full"
            id="facet-search-brand"
            phx-hook="FacetSearch"
            data-target="facet-list-brand"
          />
          <div>
            <div
              id="facet-list-brand"
              class="space-y-1 max-h-48 overflow-y-auto pr-2 scrollbar-thin animate-in fade-in slide-in-from-top-1 duration-200"
            >
              <% visible_brands =
                Enum.filter(@facets.brands, fn {id, _, count} ->
                  @show_empty_facets || count > 0 || id in @brand_filter
                end) %>
              <div
                :if={visible_brands == []}
                class="px-2 py-3 text-xs font-normal text-(--muted) italic"
              >
                None available
              </div>
              <%= for {id, name, count} <- visible_brands do %>
                <.facet_item type="brand" id={id} active={id in @brand_filter} count={count}>
                  <span class="truncate">{name}</span>
                </.facet_item>
              <% end %>
            </div>
          </div>

          <div class="mt-2 pt-2 border-t border-(--border)">
            <RavnerWeb.DS.checkbox
              checked={@show_empty_facets}
              label="Show zero-count options"
              phx-click="toggle_empty_facets"
            />
          </div>
        </div>
      </details>
      <details id="filter-org" data-popover class="group relative">
        <summary class="btn-line btn-sm list-none cursor-pointer gap-2 [&::-webkit-details-marker]:hidden">
          Organization
          <span
            :if={length(@org_filter) > 0}
            class="rounded-md bg-(--accent-soft) px-1.5 text-xs text-(--text-strong) tabular-nums"
          >
            {length(@org_filter)}
          </span>
          <.icon name="hero-chevron-down" class="size-3 transition-transform group-open:rotate-180" />
        </summary>
        <div class="absolute left-0 top-full z-40 mt-2 w-80 max-h-[28rem] overflow-y-auto card-line p-3">
          <input
            type="search"
            placeholder="Search organizations…"
            aria-label="Search organizations"
            class="input-line-sm mb-2 w-full"
            id="facet-search-org"
            phx-hook="FacetSearch"
            data-target="facet-list-org"
          />
          <div>
            <div
              id="facet-list-org"
              class="space-y-1 max-h-48 overflow-y-auto pr-2 scrollbar-thin animate-in fade-in slide-in-from-top-1 duration-200"
            >
              <% visible_orgs =
                Enum.filter(@facets.organizations, fn {id, _, count} ->
                  @show_empty_facets || count > 0 || id in @org_filter
                end) %>
              <div
                :if={visible_orgs == []}
                class="px-2 py-3 text-xs font-normal text-(--muted) italic"
              >
                None available
              </div>
              <%= for {id, name, count} <- visible_orgs do %>
                <.facet_item type="org" id={id} active={id in @org_filter} count={count}>
                  <span class="truncate">{name}</span>
                </.facet_item>
              <% end %>
            </div>
          </div>

          <div class="mt-2 pt-2 border-t border-(--border)">
            <RavnerWeb.DS.checkbox
              checked={@show_empty_facets}
              label="Show zero-count options"
              phx-click="toggle_empty_facets"
            />
          </div>
        </div>
      </details>
      <details id="filter-project" data-popover class="group relative">
        <summary class="btn-line btn-sm list-none cursor-pointer gap-2 [&::-webkit-details-marker]:hidden">
          Project
          <span
            :if={length(@project_filter) > 0}
            class="rounded-md bg-(--accent-soft) px-1.5 text-xs text-(--text-strong) tabular-nums"
          >
            {length(@project_filter)}
          </span>
          <.icon name="hero-chevron-down" class="size-3 transition-transform group-open:rotate-180" />
        </summary>
        <div class="absolute left-0 top-full z-40 mt-2 w-80 max-h-[28rem] overflow-y-auto card-line p-3">
          <input
            type="search"
            placeholder="Search projects…"
            aria-label="Search projects"
            class="input-line-sm mb-2 w-full"
            id="facet-search-project"
            phx-hook="FacetSearch"
            data-target="facet-list-project"
          />
          <div>
            <div
              id="facet-list-project"
              class="space-y-1 max-h-64 overflow-y-auto pr-2 scrollbar-thin animate-in fade-in slide-in-from-top-1 duration-200"
            >
              <% visible_projects =
                Enum.filter(@facets.projects, fn {id, _, count} ->
                  @show_empty_facets || count > 0 || id in @project_filter
                end) %>
              <div
                :if={visible_projects == []}
                class="px-2 py-3 text-xs font-normal text-(--muted) italic"
              >
                None available
              </div>
              <%= for {id, name, count} <- visible_projects do %>
                <.facet_item type="project" id={id} active={id in @project_filter} count={count}>
                  <span class="truncate">{name}</span>
                </.facet_item>
              <% end %>
            </div>
          </div>

          <div class="mt-2 pt-2 border-t border-(--border)">
            <RavnerWeb.DS.checkbox
              checked={@show_empty_facets}
              label="Show zero-count options"
              phx-click="toggle_empty_facets"
            />
          </div>
        </div>
      </details>
      <details id="filter-status" data-popover class="group relative">
        <summary class="btn-line btn-sm list-none cursor-pointer gap-2 [&::-webkit-details-marker]:hidden">
          Status
          <span
            :if={length(@lifecycle_filter) > 0}
            class="rounded-md bg-(--accent-soft) px-1.5 text-xs text-(--text-strong) tabular-nums"
          >
            {length(@lifecycle_filter)}
          </span>
          <.icon name="hero-chevron-down" class="size-3 transition-transform group-open:rotate-180" />
        </summary>
        <div class="absolute left-0 top-full z-40 mt-2 w-80 max-h-[28rem] overflow-y-auto card-line p-3">
          <div>
            <div class="space-y-1 animate-in fade-in slide-in-from-top-1 duration-200">
              <%= for {state, label, color} <- lifecycle_options() do %>
                <% count =
                  Enum.find_value(@facets.lifecycle, 0, fn {s, c} -> if s == state, do: c end) %>
                <% active = state in @lifecycle_filter %>
                <.facet_item
                  :if={@show_empty_facets || count > 0 || active}
                  type="lifecycle"
                  id={state}
                  active={active}
                  count={count}
                >
                  <span class={["size-1.5 rounded-full shrink-0", color]}></span>
                  <span>{label}</span>
                </.facet_item>
              <% end %>
            </div>
          </div>

          <div class="mt-2 pt-2 border-t border-(--border)">
            <RavnerWeb.DS.checkbox
              checked={@show_empty_facets}
              label="Show zero-count options"
              phx-click="toggle_empty_facets"
            />
          </div>
        </div>
      </details>
      <details id="filter-technical" data-popover class="group relative">
        <summary class="btn-line btn-sm list-none cursor-pointer gap-2 [&::-webkit-details-marker]:hidden">
          Technical
          <span
            :if={length(@technical_status_filter) > 0}
            class="rounded-md bg-(--accent-soft) px-1.5 text-xs text-(--text-strong) tabular-nums"
          >
            {length(@technical_status_filter)}
          </span>
          <.icon name="hero-chevron-down" class="size-3 transition-transform group-open:rotate-180" />
        </summary>
        <div class="absolute left-0 top-full z-40 mt-2 w-80 max-h-[28rem] overflow-y-auto card-line p-3">
          <div>
            <div class="space-y-1 animate-in fade-in slide-in-from-top-1 duration-200">
              <%= for {status, label, _icon} <- technical_status_options() do %>
                <% count =
                  Enum.find_value(@facets.technical_status, 0, fn {s, c} ->
                    if s == status, do: c
                  end) %>
                <% active = status in @technical_status_filter %>
                <.facet_item
                  :if={@show_empty_facets || count > 0 || active}
                  type="technical_status"
                  id={status}
                  active={active}
                  count={count}
                >
                  <.technical_status_indicator status={status} variant={:icon} class="size-3.5" />
                  <span>{label}</span>
                </.facet_item>
              <% end %>
            </div>
          </div>

          <div class="mt-2 pt-2 border-t border-(--border)">
            <RavnerWeb.DS.checkbox
              checked={@show_empty_facets}
              label="Show zero-count options"
              phx-click="toggle_empty_facets"
            />
          </div>
        </div>
      </details>
      <details id="filter-technology" data-popover class="group relative">
        <summary class="btn-line btn-sm list-none cursor-pointer gap-2 [&::-webkit-details-marker]:hidden">
          Technology
          <span
            :if={length(@technology_filter) > 0}
            class="rounded-md bg-(--accent-soft) px-1.5 text-xs text-(--text-strong) tabular-nums"
          >
            {length(@technology_filter)}
          </span>
          <.icon name="hero-chevron-down" class="size-3 transition-transform group-open:rotate-180" />
        </summary>
        <div class="absolute left-0 top-full z-40 mt-2 w-80 max-h-[28rem] overflow-y-auto card-line p-3">
          <div>
            <div class="space-y-2 animate-in fade-in slide-in-from-top-1 duration-200">
              <div class="flex items-center gap-1.5">
                <form
                  phx-change="filter_tech_facet"
                  id="tech-facet-search-form"
                  class="relative flex-1"
                >
                  <.icon
                    name="hero-magnifying-glass"
                    class="w-3 h-3 text-(--muted) absolute left-2 top-1/2 -translate-y-1/2 pointer-events-none"
                  />
                  <input
                    id="tech-facet-search"
                    type="text"
                    name="q"
                    value={@tech_search}
                    placeholder="Filter tech…"
                    phx-debounce="100"
                    autocomplete="off"
                    class="w-full pl-6 pr-2 py-1 text-xs bg-(--surface-raised) border border-(--border) rounded-sm text-(--text-strong) placeholder:text-(--muted) focus:outline-none focus:border-(--border-strong)"
                  />
                </form>
                <button
                  id="tech-facet-sort"
                  type="button"
                  phx-click="toggle_tech_sort"
                  title="Toggle sort order (Most common vs Alphabetical)"
                  class="px-1.5 py-1 text-xs font-mono border border-(--border) rounded-sm text-(--muted) hover:text-(--text-strong) hover:border-(--border-strong) transition-colors cursor-pointer shrink-0"
                >
                  {if @tech_sort == "count", do: "Top", else: "A-Z"}
                </button>
              </div>

              <div class="space-y-0.5 max-h-80 overflow-y-auto pr-2 scrollbar-thin">
                <% q = @tech_search |> String.trim() |> String.downcase() %>
                <% visible_technologies =
                  @facets.technologies
                  |> Enum.filter(fn {base, %{total: count, versions: versions}} ->
                    has_active_ver =
                      Enum.any?(versions, fn {_, _, orig} -> orig in @technology_filter end)

                    matches_count =
                      @show_empty_facets || count > 0 || base in @technology_filter || has_active_ver

                    matches_search =
                      q == "" ||
                        String.contains?(String.downcase(base), q) ||
                        Enum.any?(versions, fn {ver, _, _} ->
                          String.contains?(String.downcase(ver), q)
                        end)

                    matches_count && matches_search
                  end)
                  |> then(fn list ->
                    if @tech_sort == "alpha" do
                      Enum.sort_by(list, fn {base, _} -> String.downcase(base) end)
                    else
                      Enum.sort_by(list, fn {base, %{total: total}} ->
                        {-total, String.downcase(base)}
                      end)
                    end
                  end) %>
                <div
                  :if={visible_technologies == []}
                  class="px-2 py-3 text-xs font-normal text-(--muted) italic"
                >
                  {if q != "", do: "No matching technologies", else: "None detected"}
                </div>
                <%= for {base, %{total: total, versions: versions}} <- visible_technologies do %>
                  <% has_versions = versions != [] %>
                  <% active_ver_count =
                    Enum.count(versions, fn {_, _, orig} -> orig in @technology_filter end) %>
                  <% is_expanded = MapSet.member?(@expanded_facets, "tech:#{base}") %>
                  <% base_active = base in @technology_filter %>
                  <div class="group">
                    <div class="flex items-center">
                      <button
                        :if={has_versions}
                        type="button"
                        phx-click="toggle_facet_group"
                        phx-value-group={"tech:#{base}"}
                        class="w-4 h-4 flex items-center justify-center text-(--muted) hover:text-(--text) shrink-0 cursor-pointer"
                        title={"#{length(versions)} version(s)"}
                      >
                        <.icon
                          name={if is_expanded, do: "hero-chevron-down", else: "hero-chevron-right"}
                          class="w-3 h-3"
                        />
                      </button>
                      <span :if={!has_versions} class="w-4"></span>
                      <button
                        type="button"
                        phx-click="toggle_facet"
                        phx-value-type="technology"
                        phx-value-id={base}
                        class={[
                          "flex-1 flex items-center justify-between gap-2 px-2 py-1.5 text-left text-2xs font-normal transition-all cursor-pointer rounded-sm",
                          cond do
                            base_active ->
                              "bg-(--accent-soft) text-(--text-strong)"

                            active_ver_count > 0 ->
                              "bg-(--info-soft) text-(--info) border border-(--info)/40 bg-(--info-soft)/40 text-(--info) border-(--info)/40"

                            true ->
                              "text-(--text) hover:bg-(--surface-muted)"
                          end
                        ]}
                      >
                        <span class="truncate font-medium flex items-center gap-1.5">
                          <span class="truncate">{base}</span>
                          <span
                            :if={active_ver_count > 0}
                            class="text-xs font-mono px-1 rounded bg-(--info)/70 text-(--info) bg-(--info) shrink-0"
                          >
                            {active_ver_count}v
                          </span>
                        </span>
                        <span class={[
                          "tabular-nums text-xs shrink-0",
                          if(base_active,
                            do: "text-(--muted)",
                            else: "text-(--muted)"
                          )
                        ]}>
                          {total}
                        </span>
                      </button>
                    </div>
                    <div
                      :if={has_versions && is_expanded}
                      class="ml-4 pl-2 border-l border-(--border) space-y-0.5 mt-0.5"
                    >
                      <%= for {ver, count, original} <- versions do %>
                        <% ver_active = original in @technology_filter %>
                        <button
                          type="button"
                          phx-click="toggle_facet"
                          phx-value-type="technology"
                          phx-value-id={original}
                          class={[
                            "w-full flex items-center justify-between gap-2 px-2 py-1 text-left text-xs font-normal transition-all cursor-pointer rounded-sm",
                            if(ver_active,
                              do: "bg-(--info) text-(--on-accent)",
                              else: "text-(--muted) hover:bg-(--surface-muted)"
                            )
                          ]}
                        >
                          <span class="truncate font-mono">{ver}</span>
                          <span class={[
                            "tabular-nums text-xs",
                            if(ver_active,
                              do: "text-(--info)",
                              else: "text-(--muted)"
                            )
                          ]}>
                            {count}
                          </span>
                        </button>
                      <% end %>
                    </div>
                  </div>
                <% end %>
              </div>
            </div>
          </div>

          <div class="mt-2 pt-2 border-t border-(--border)">
            <RavnerWeb.DS.checkbox
              checked={@show_empty_facets}
              label="Show zero-count options"
              phx-click="toggle_empty_facets"
            />
          </div>
        </div>
      </details>
      <script :type={Phoenix.LiveView.ColocatedHook} name=".FilterPopovers">
        export default {
          mounted() {
            const closeAll = (except) =>
              this.el.querySelectorAll("details[open]").forEach((d) => {
                if (d !== except) d.open = false;
              });
            this.onToggle = (e) => {
              if (e.target.tagName === "DETAILS" && e.target.open) closeAll(e.target);
            };
            this.onDocClick = (e) => {
              this.el.querySelectorAll("details[open]").forEach((d) => {
                if (!d.contains(e.target)) d.open = false;
              });
            };
            this.onKey = (e) => {
              if (e.key === "Escape") closeAll(null);
            };
            this.el.addEventListener("toggle", this.onToggle, true);
            document.addEventListener("click", this.onDocClick);
            document.addEventListener("keydown", this.onKey);
          },
          destroyed() {
            this.el.removeEventListener("toggle", this.onToggle, true);
            document.removeEventListener("click", this.onDocClick);
            document.removeEventListener("keydown", this.onKey);
          }
        }
      </script>
    </div>
    """
  end
end
