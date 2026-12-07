defmodule RavnerWeb.AdminLive.DirectorySyncUiTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.AccountsFixtures
  alias Ravner.Inventory

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin, name: "Admin Root"})
    %{conn: log_in_user(conn, admin), admin: admin}
  end

  describe "/admin/users Scope Preview and 1-click Sync" do
    test "shows scope warning for unlinked scoped user and links profile on click", %{
      conn: conn
    } do
      pm =
        AccountsFixtures.user_fixture(%{
          role: :project_manager,
          name: "Anna Nowak",
          email: "anna.nowak@example.com"
        })

      {:ok, view, html} = live(conn, ~p"/admin/users")

      assert html =~ "No linked profile"
      assert has_element?(view, "#btn-link-person-#{pm.id}")

      view
      |> element("#btn-link-person-#{pm.id}")
      |> render_click()

      refute has_element?(view, "#btn-link-person-#{pm.id}")
      assert render(view) =~ "Anna Nowak"
      assert render(view) =~ "0 projects · 0 domains"
    end

    test "auto-links matching unlinked people by email", %{conn: conn, admin: admin} do
      user =
        AccountsFixtures.user_fixture(%{
          role: :project_manager,
          name: "Jan Kowalski",
          email: "jan.kowalski@example.com"
        })

      {:ok, _person} =
        Inventory.create_person(
          %{
            first_name: "Jan",
            last_name: "Kowalski",
            email: "JAN.KOWALSKI@example.com"
          },
          actor: admin
        )

      {:ok, view, _html} = live(conn, ~p"/admin/users")
      assert has_element?(view, "#btn-link-person-#{user.id}")

      view
      |> element("#btn-auto-link-people")
      |> render_click()

      refute has_element?(view, "#btn-link-person-#{user.id}")
      assert render(view) =~ "Linked 1 matching profile by email."
    end
  end

  describe "/admin/people ChatOps handles and 1-click Invite" do
    test "displays Contact only, ChatOps handles, and prefills invite form", %{
      conn: conn,
      admin: admin
    } do
      {:ok, person} =
        Inventory.create_person(
          %{
            first_name: "Marek",
            last_name: "Zielinski",
            email: "marek.zielinski@example.com",
            teams_handle: "marek.z@corp.example",
            slack_handle: "@mzielinski",
            telegram_handle: "@marekz"
          },
          actor: admin
        )

      {:ok, view, html} = live(conn, ~p"/admin/people")

      assert html =~ "Contact only"
      assert html =~ "Teams: marek.z@corp.example"
      assert html =~ "Slack: @mzielinski"
      assert html =~ "TG: @marekz"
      assert has_element?(view, "#btn-invite-person-#{person.id}")

      {:ok, _invite_view, invite_html} =
        live(
          conn,
          ~p"/admin/invites/new?#{%{email: person.email, name: "Marek Zielinski"}}"
        )

      assert invite_html =~ "marek.zielinski@example.com"
      assert invite_html =~ "Marek Zielinski"
    end

    test "persists ChatOps handles when creating a person via the form", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/admin/people/new")

      assert has_element?(view, "#person-form")

      view
      |> form("#person-form", %{
        person: %{
          first_name: "Ewa",
          last_name: "Kaminska",
          email: "ewa.kaminska@example.com",
          teams_handle: "ewa.k@corp.example",
          slack_handle: "U998877",
          telegram_handle: "@ewak"
        }
      })
      |> render_submit()

      {:ok, _index_view, html} = live(conn, ~p"/admin/people")
      assert html =~ "Teams: ewa.k@corp.example"
      assert html =~ "Slack: U998877"
      assert html =~ "TG: @ewak"
    end
  end
end
