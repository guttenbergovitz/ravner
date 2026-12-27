defmodule RavnerWeb.AdminLive.AssetTriageTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Domains
  alias Ravner.Inventory

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    {:ok, conn: log_in_user(conn, admin), admin: admin}
  end

  describe "/admin/triage LiveView" do
    test "lists every domain, not only the first page", %{conn: conn, admin: admin} do
      for n <- 1..30 do
        name = "page#{String.pad_leading(to_string(n), 2, "0")}.example.com"
        {:ok, _} = Domains.create_domain(%{name: name}, actor: admin)
      end

      {:ok, _view, html} = live(conn, ~p"/admin/triage")
      assert html =~ "page30.example.com"
    end

    test "filters domains with wildcard, selects all filtered, and bulk-assigns project and application",
         %{conn: conn, admin: admin} do
      opts = [actor: admin]
      uniq = System.unique_integer([:positive])

      {:ok, org} =
        Inventory.create_organization(
          %{name: "Triage Org #{uniq}", slug: "triage-org-#{uniq}", type: :internal},
          opts
        )

      {:ok, project} =
        Inventory.create_project(
          %{name: "Triage Proj #{uniq}", slug: "triage-proj-#{uniq}", organization_id: org.id},
          opts
        )

      {:ok, app} =
        Inventory.create_application(
          %{
            name: "Triage App #{uniq}",
            slug: "triage-app-#{uniq}",
            app_type: "website",
            project_id: project.id
          },
          opts
        )

      {:ok, d1} = Domains.create_domain(%{name: "shop-#{uniq}.triage-brand.test"}, opts)
      {:ok, d2} = Domains.create_domain(%{name: "blog-#{uniq}.triage-brand.test"}, opts)
      {:ok, other} = Domains.create_domain(%{name: "unrelated-#{uniq}.other.test"}, opts)

      {:ok, view, _html} = live(conn, ~p"/admin/triage")

      # Wildcard filter matches only *.triage-brand.test
      filtered_html =
        view
        |> form("#triage-search-form", %{"q" => "*.triage-brand.test"})
        |> render_change()

      assert filtered_html =~ d1.name
      assert filtered_html =~ d2.name
      refute filtered_html =~ other.name

      view |> element("#triage-select-all") |> render_click()
      assert has_element?(view, "#triage-bulk-panel")

      view
      |> form("#triage-bulk-form", %{
        "project_id" => to_string(project.id),
        "application_id" => to_string(app.id)
      })
      |> render_submit()

      assert Domains.get_domain!(d1.id).project_id == project.id
      assert Domains.get_domain!(d2.id).project_id == project.id
      assert is_nil(Domains.get_domain!(other.id).project_id)
      assert length(Inventory.list_application_domains(app.id)) == 2
    end

    test "bulk assigns PM and PO on Projects tab and Criticality on Applications tab", %{
      conn: conn,
      admin: admin
    } do
      opts = [actor: admin]
      uniq = System.unique_integer([:positive])

      {:ok, pm} =
        Inventory.create_person(
          %{first_name: "Ewa", last_name: "PM", email: "pm-#{uniq}@t.test"},
          opts
        )

      {:ok, po} =
        Inventory.create_person(
          %{first_name: "Piotr", last_name: "PO", email: "po-#{uniq}@t.test"},
          opts
        )

      {:ok, org} =
        Inventory.create_organization(
          %{name: "T2 Org #{uniq}", slug: "t2-org-#{uniq}", type: :internal},
          opts
        )

      {:ok, proj} =
        Inventory.create_project(
          %{name: "Orphan Proj #{uniq}", slug: "orphan-proj-#{uniq}", organization_id: org.id},
          opts
        )

      {:ok, app} =
        Inventory.create_application(
          %{name: "Orphan App #{uniq}", slug: "orphan-app-#{uniq}", app_type: "api"},
          opts
        )

      {:ok, view, _html} = live(conn, ~p"/admin/triage")

      # Projects tab
      view |> element("#triage-tab-projects") |> render_click()
      view |> element("#triage-check-#{proj.id}") |> render_click()

      view
      |> form("#triage-bulk-form", %{
        "project_manager_id" => to_string(pm.id),
        "product_owner_id" => to_string(po.id)
      })
      |> render_submit()

      reloaded_proj = Inventory.get_project!(proj.id)
      assert reloaded_proj.project_manager_id == pm.id
      assert reloaded_proj.product_owner_id == po.id

      # Applications tab
      view |> element("#triage-tab-applications") |> render_click()
      view |> element("#triage-check-#{app.id}") |> render_click()

      view
      |> form("#triage-bulk-form", %{
        "project_id" => to_string(proj.id),
        "criticality" => "mission_critical",
        "code_custody" => "agency"
      })
      |> render_submit()

      reloaded_app = Inventory.get_application!(app.id)
      assert reloaded_app.project_id == proj.id
      assert reloaded_app.criticality == "mission_critical"
      assert reloaded_app.code_custody == "agency"
    end
  end
end
