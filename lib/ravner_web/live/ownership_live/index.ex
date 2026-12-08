defmodule RavnerWeb.OwnershipLive.Index do
  use RavnerWeb, :live_view

  alias Ravner.Inventory.OwnershipStats

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns[:current_scope]
    stats = OwnershipStats.dashboard_stats(scope)

    all_brands =
      OwnershipStats.list_brands_with_stats()
      |> filter_brands_by_scope(scope)

    orphaned = OwnershipStats.orphaned_stats(scope)

    {:ok,
     socket
     |> assign(:page_title, "Ownership")
     |> assign(:stats, stats)
     |> assign(:all_brands, all_brands)
     |> assign(:brands, all_brands)
     |> assign(:orphaned, orphaned)
     |> assign(:search_query, "")
     |> assign(:only_with_gaps?, false)}
  end

  defp filter_brands_by_scope(brands, nil), do: brands
  defp filter_brands_by_scope(brands, %{global?: true}), do: brands

  defp filter_brands_by_scope(brands, scope) do
    Enum.filter(brands, &(&1.id in scope.brand_ids))
  end

  @impl true
  def handle_params(_params, _url, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("search", %{"query" => query}, socket) do
    filtered =
      apply_brand_filters(socket.assigns.all_brands, query, socket.assigns.only_with_gaps?)

    {:noreply, assign(socket, brands: filtered, search_query: query)}
  end

  @impl true
  def handle_event("toggle_only_gaps", _params, socket) do
    next = !socket.assigns.only_with_gaps?
    filtered = apply_brand_filters(socket.assigns.all_brands, socket.assigns.search_query, next)
    {:noreply, assign(socket, brands: filtered, only_with_gaps?: next)}
  end

  defp apply_brand_filters(all_brands, query, only_with_gaps?) do
    search_term = query |> String.trim() |> String.downcase()

    Enum.filter(all_brands, fn brand ->
      matches_query? =
        search_term == "" or
          String.contains?(String.downcase(brand.name || ""), search_term) or
          (is_binary(brand.display_name) and
             String.contains?(String.downcase(brand.display_name), search_term))

      matches_gaps? =
        not only_with_gaps? or
          brand.orgs_count == 0 or
          Map.get(brand, :projects_count, 0) == 0

      matches_query? and matches_gaps?
    end)
  end
end
