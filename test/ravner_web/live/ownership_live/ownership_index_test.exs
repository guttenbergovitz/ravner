defmodule RavnerWeb.OwnershipLive.OwnershipIndexTest do
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Inventory

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    conn = log_in_user(conn, admin)

    uid = System.unique_integer([:positive])

    {:ok, brand} =
      Inventory.create_brand(
        %{name: "Alpha Corp #{uid}", slug: "alpha-corp-#{uid}"},
        actor: admin
      )

    {:ok, org} =
      Inventory.create_organization(
        %{name: "Alpha Digital #{uid}", slug: "alpha-digital-#{uid}", brand_id: brand.id},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "Alpha Web #{uid}", slug: "alpha-web-#{uid}", organization_id: org.id},
        actor: admin
      )

    {:ok, conn: conn, admin: admin, brand: brand, org: org, project: project}
  end

  describe "Ownership Dashboard (/ownership)" do
    test "renders dashboard with attention alerts for unassigned PM and PO", %{
      conn: conn,
      brand: brand
    } do
      {:ok, _view, html} = live(conn, ~p"/ownership")

      assert html =~ "Ownership"
      assert html =~ brand.name

      # "Needs Attention" sidebar should flag projects without PM and PO
      assert html =~ "Needs Attention"
      assert html =~ "Projects without Project Manager"
      assert html =~ "Projects without Product Owner"
    end

    test "compact filter bar searches on every change and clears through the search event", %{
      conn: conn,
      brand: brand
    } do
      {:ok, view, _html} = live(conn, ~p"/ownership")

      brand_link = "a[href='/ownership/brands/#{brand.id}']"
      assert has_element?(view, "#brand-search-form")
      assert has_element?(view, brand_link)
      refute has_element?(view, "#brand-search-reset")

      view
      |> form("#brand-search-form", %{"query" => "Zeta"})
      |> render_change()

      refute has_element?(view, brand_link)
      assert has_element?(view, "#brand-search-count", "0 of 1 results")
      assert has_element?(view, "#brand-search-reset", "Clear")

      view
      |> element("#brand-search-reset")
      |> render_click()

      assert has_element?(view, brand_link)
      refute has_element?(view, "#brand-search-reset")
    end
  end
end
