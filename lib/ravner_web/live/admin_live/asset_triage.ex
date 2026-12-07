defmodule RavnerWeb.AdminLive.AssetTriage do
  @moduledoc """
  Unified Asset Triage & Bulk Ownership Classification Workbench (`/admin/triage`).

  Allows admins and editors to quickly filter unclassified (or all) Domains,
  Projects, Applications, and Repositories by substring or wildcard pattern,
  select entire filtered batches, and apply Ash-audited bulk ownership assignments.
  """
  use RavnerWeb, :live_view

  alias Ravner.Domains
  alias Ravner.Inventory

  @allowed_tabs %{
    "domains" => :domains,
    "projects" => :projects,
    "applications" => :applications,
    "repositories" => :repositories
  }

  @lifecycle_map %{
    "priority" => :priority,
    "active" => :active,
    "under_review" => :under_review,
    "deprecated" => :deprecated,
    "abandoned" => :abandoned
  }

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Asset Triage & Bulk Classification")
     |> assign(:active_tab, :domains)
     |> assign(:search_query, "")
     |> assign(:unclassified_only?, true)
     |> assign(:selected_ids, %{})
     |> load_lookups()
     |> load_tab_data()}
  end

  @impl true
  def handle_params(params, _url, socket) do
    tab = Map.get(@allowed_tabs, Map.get(params, "tab", "domains"), socket.assigns.active_tab)

    socket =
      if tab != socket.assigns.active_tab do
        socket
        |> assign(:active_tab, tab)
        |> assign(:selected_ids, %{})
        |> load_tab_data()
      else
        socket
      end

    {:noreply, socket}
  end

  @impl true
  def handle_event("set_tab", %{"tab" => tab_str}, socket) do
    case Map.fetch(@allowed_tabs, tab_str) do
      {:ok, tab} ->
        {:noreply,
         socket
         |> assign(:active_tab, tab)
         |> assign(:selected_ids, %{})
         |> load_tab_data()}

      :error ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_event("search", %{"q" => query}, socket) do
    {:noreply,
     socket
     |> assign(:search_query, query)
     |> apply_filters()}
  end

  @impl true
  def handle_event("toggle_unclassified", _params, socket) do
    {:noreply,
     socket
     |> assign(:unclassified_only?, !socket.assigns.unclassified_only?)
     |> assign(:selected_ids, %{})
     |> apply_filters()}
  end

  @impl true
  def handle_event("toggle_select", %{"id" => id_str}, socket) do
    id = String.to_integer(id_str)
    selected = socket.assigns.selected_ids

    updated =
      if Map.has_key?(selected, id),
        do: Map.delete(selected, id),
        else: Map.put(selected, id, true)

    {:noreply, assign(socket, :selected_ids, updated)}
  end

  @impl true
  def handle_event("select_all_filtered", _params, socket) do
    selected =
      socket.assigns.filtered_items
      |> Map.new(&{&1.id, true})

    {:noreply, assign(socket, :selected_ids, selected)}
  end

  @impl true
  def handle_event("clear_selection", _params, socket) do
    {:noreply, assign(socket, :selected_ids, %{})}
  end

  @impl true
  def handle_event("apply_bulk", params, socket) do
    ids = Map.keys(socket.assigns.selected_ids)
    actor = socket.assigns.current_scope.user

    if ids == [] do
      {:noreply, put_flash(socket, :error, "Select at least one asset first.")}
    else
      case execute_bulk(socket.assigns.active_tab, ids, params, actor) do
        {:ok, count} ->
          {:noreply,
           socket
           |> assign(:selected_ids, %{})
           |> load_tab_data()
           |> put_flash(:info, "Updated #{count} #{tab_noun(socket.assigns.active_tab)}.")}

        {:error, :no_changes} ->
          {:noreply, put_flash(socket, :error, "Choose at least one field to assign.")}

        {:error, :forbidden} ->
          {:noreply, put_flash(socket, :error, "You do not have permission for this action.")}

        {:error, reason} ->
          {:noreply, put_flash(socket, :error, "Bulk assignment failed: #{inspect(reason)}")}
      end
    end
  end

  # ── Bulk Execution ──────────────────────────────────────────────────────────

  defp execute_bulk(:domains, ids, params, actor) do
    opts = [actor: actor]

    steps =
      []
      |> maybe_add_step(parse_int(params["brand_id"]), fn bid ->
        Domains.bulk_assign(ids, :brand, bid, opts)
      end)
      |> maybe_add_step(parse_int(params["organization_id"]), fn oid ->
        Domains.bulk_assign(ids, :org, oid, opts)
      end)
      |> maybe_add_step(parse_int(params["project_id"]), fn pid ->
        Domains.bulk_assign(ids, :project, pid, opts)
      end)
      |> maybe_add_step(parse_int(params["application_id"]), fn aid ->
        Domains.bulk_attach_application(ids, aid, opts)
      end)
      |> maybe_add_step(Map.get(@lifecycle_map, params["lifecycle"]), fn lc ->
        Domains.bulk_set_lifecycle(ids, lc, opts)
      end)

    run_steps(steps, length(ids))
  end

  defp execute_bulk(:projects, ids, params, actor) do
    attrs = %{
      project_manager_id: parse_int(params["project_manager_id"]),
      product_owner_id: parse_int(params["product_owner_id"]),
      organization_id: parse_int(params["organization_id"])
    }

    Inventory.bulk_assign_projects(ids, attrs, actor: actor)
  end

  defp execute_bulk(:applications, ids, params, actor) do
    attrs = %{
      project_id: parse_int(params["project_id"]),
      criticality: blank_to_nil(params["criticality"]),
      code_custody: blank_to_nil(params["code_custody"]),
      documentation_status: blank_to_nil(params["documentation_status"])
    }

    Inventory.bulk_classify_applications(ids, attrs, actor: actor)
  end

  defp execute_bulk(:repositories, ids, params, actor) do
    attrs = %{
      project_id: parse_int(params["project_id"]),
      application_id: parse_int(params["application_id"]),
      role: blank_to_nil(params["role"]) || "primary"
    }

    Inventory.bulk_assign_repositories(ids, attrs, actor: actor)
  end

  defp maybe_add_step(steps, nil, _fun), do: steps
  defp maybe_add_step(steps, val, fun), do: steps ++ [fn -> fun.(val) end]

  defp run_steps([], _count), do: {:error, :no_changes}

  defp run_steps(steps, count) do
    Enum.reduce_while(steps, {:ok, count}, fn step, _acc ->
      case step.() do
        {:ok, _} -> {:cont, {:ok, count}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  # ── Data Loading & Filtering ────────────────────────────────────────────────

  defp load_lookups(socket) do
    socket
    |> assign(:brands, Inventory.list_brands())
    |> assign(:organizations, Inventory.list_organizations())
    |> assign(:projects, Inventory.list_projects())
    |> assign(:people, Inventory.list_people())
    |> assign(:applications, Inventory.list_applications())
  end

  defp load_tab_data(socket) do
    raw_items = fetch_items_for_tab(socket.assigns.active_tab)

    socket
    |> assign(:summary, Inventory.triage_summary())
    |> assign(:raw_items, raw_items)
    |> apply_filters()
  end

  defp fetch_items_for_tab(:domains), do: Domains.list_domains_filtered(per_page: 500).domains
  defp fetch_items_for_tab(:projects), do: Inventory.list_projects()
  defp fetch_items_for_tab(:applications), do: Inventory.list_applications()
  defp fetch_items_for_tab(:repositories), do: Inventory.list_all_repositories()

  defp apply_filters(socket) do
    tab = socket.assigns.active_tab
    query = String.trim(socket.assigns.search_query)
    only_unclassified? = socket.assigns.unclassified_only?

    filtered =
      socket.assigns.raw_items
      |> Enum.filter(fn item ->
        (not only_unclassified? or unclassified?(tab, item)) and matches_query?(tab, item, query)
      end)

    assign(socket, :filtered_items, filtered)
  end

  defp unclassified?(:domains, d), do: is_nil(d.project_id)
  defp unclassified?(:projects, p), do: is_nil(p.project_manager_id) or is_nil(p.product_owner_id)

  defp unclassified?(:applications, a),
    do: is_nil(a.project_id) or a.documentation_status == "undocumented"

  defp unclassified?(:repositories, r) do
    apps = Map.get(r, :applications)
    no_apps? = not is_list(apps) or apps == []
    is_nil(r.project_id) or no_apps?
  end

  defp matches_query?(_tab, _item, ""), do: true

  defp matches_query?(tab, item, query) do
    haystack = item_search_text(tab, item) |> String.downcase()
    pattern = String.downcase(query)

    if String.contains?(pattern, "*") do
      pattern
      |> String.split("*", trim: true)
      |> matches_segments?(haystack)
    else
      String.contains?(haystack, pattern)
    end
  end

  defp matches_segments?([], _haystack), do: true

  defp matches_segments?([seg | rest], haystack) do
    case :binary.match(haystack, seg) do
      {pos, len} ->
        remaining = binary_part(haystack, pos + len, byte_size(haystack) - pos - len)
        matches_segments?(rest, remaining)

      :nomatch ->
        false
    end
  end

  defp item_search_text(:domains, d), do: d.name || ""
  defp item_search_text(:projects, p), do: "#{p.name} #{p.slug}"
  defp item_search_text(:applications, a), do: "#{a.name} #{a.slug} #{a.app_type}"
  defp item_search_text(:repositories, r), do: "#{r.external_id} #{r.url} #{r.provider}"

  defp parse_int(nil), do: nil
  defp parse_int(""), do: nil

  defp parse_int(str) when is_binary(str) do
    case Integer.parse(str) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp parse_int(n) when is_integer(n), do: n

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(val), do: val

  defp tab_noun(:domains), do: "domain(s)"
  defp tab_noun(:projects), do: "project(s)"
  defp tab_noun(:applications), do: "application(s)"
  defp tab_noun(:repositories), do: "repository(ies)"

  def person_label(p) do
    name =
      [p.first_name, p.last_name] |> Enum.reject(&is_nil/1) |> Enum.join(" ") |> String.trim()

    if name == "", do: p.email || "Person ##{p.id}", else: "#{name} (#{p.email || "no email"})"
  end
end
