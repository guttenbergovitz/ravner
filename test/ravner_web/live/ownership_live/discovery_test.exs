defmodule RavnerWeb.OwnershipLive.DiscoveryTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Ravner.AccountsFixtures

  alias Ravner.{Domains, Inventory}

  setup do
    admin = user_fixture(%{role: :admin})
    {:ok, org} = Inventory.create_organization(%{name: "Acme", slug: "acme-d"}, actor: admin)

    {:ok, ours} =
      Domains.create_domain(
        %{name: "ours.example.com", lifecycle_state: :active, organization_id: org.id},
        actor: admin
      )

    {:ok, _} =
      Domains.create_domain(%{name: "loose.example.com", lifecycle_state: :active}, actor: admin)

    {:ok, _} =
      Inventory.record_discovery(ours, %{"application_name" => "Shop", "source" => "Marek"},
        actor: admin
      )

    %{admin: admin, org: org}
  end

  test "shows whom to ask and narrows by step and by company",
       %{conn: conn, admin: admin} = ctx do
    {:ok, view, _} = live(log_in_user(conn, admin), ~p"/ownership/discovery")
    assert has_element?(view, "[data-ask=Marek]", "Is it really Shop?")
    assert has_element?(view, "[data-ask='Nobody to ask yet']", "loose.example.com")

    view |> element("#discovery-step-assumed") |> render_click()
    assert has_element?(view, "[data-ask=Marek]")
    refute render(view) =~ "loose.example.com"

    view |> element("#discovery-step-assumed") |> render_click()
    view |> form("#discovery-company-filter", company: ctx.org.id) |> render_change()
    assert_patch(view, ~p"/ownership/discovery?company=#{ctx.org.id}")
    refute render(view) =~ "loose.example.com"

    view |> form("#discovery-company-filter", company: "none") |> render_change()
    assert render(view) =~ "loose.example.com"
    refute has_element?(view, "[data-ask=Marek]")
  end

  test "a person with a limited scope sees only their domains", %{conn: conn} do
    pm = user_fixture(%{role: :project_manager})
    {:ok, view, _} = live(log_in_user(conn, pm), ~p"/ownership/discovery")
    refute render(view) =~ "example.com\""
    refute has_element?(view, "[data-ask]")
  end

  test "the source answers from this page without editor rights", %{conn: conn, admin: admin} do
    pm = user_fixture(%{role: :project_manager})
    {:ok, person} = Ravner.Accounts.ensure_person_for_user(pm, actor: admin)
    {:ok, domain} = Domains.create_domain(%{name: "mine.example.com"}, actor: admin)

    {:ok, note} =
      Inventory.record_discovery(
        domain,
        %{"body" => "PM built it", "source" => Inventory.discovery_person_label(person)},
        actor: admin
      )

    {:ok, view, _} = live(log_in_user(conn, pm), ~p"/ownership/discovery")
    assert has_element?(view, "#discovery-waiting", "PM built it")
    view |> element("#discovery-yes-#{note.id}") |> render_click()
    refute has_element?(view, "#discovery-waiting")

    assert [%{certainty: "confirmed", confirmed_by_id: id}] =
             Inventory.list_discovery_notes_for_domain(domain.id)

    assert id == pm.id
  end

  describe "collecting clues" do
    # Only queue: running the checks would connect to the sites.
    defp open_queue_only(conn, user, path) do
      Process.put(:oban_testing, :manual)
      {:ok, view, _} = live(log_in_user(conn, user), path)

      # The page runs in its own process, which would otherwise run the jobs at once.
      :sys.replace_state(view.pid, fn state ->
        Process.put(:oban_testing, :manual)
        state
      end)

      view
    end

    defp queued do
      for %{args: args} <- Ravner.Repo.all(Oban.Job), uniq: true do
        {args["domain_id"], args["scan_type"]}
      end
      |> Enum.sort()
    end

    test "queues light checks once, for domains without an application or a recent check",
         %{conn: conn, admin: admin} do
      new = fn name, state ->
        {:ok, d} = Domains.create_domain(%{name: name, lifecycle_state: state}, actor: admin)
        d.id
      end

      recent = new.("recent.example.com", :active)
      stale = new.("stale.example.com", :active)
      now = DateTime.utc_now(:second)
      {:ok, _} = Domains.upsert_domain_metadata(recent, %{http_scanned_at: now})
      old = DateTime.add(now, -8, :day)
      {:ok, _} = Domains.upsert_domain_metadata(stale, %{http_scanned_at: old})
      loose = Ravner.Repo.get_by!(Domains.Domain, name: "loose.example.com").id

      view = open_queue_only(conn, admin, ~p"/ownership/discovery")
      assert has_element?(view, "#discovery-collect", "2 domains without an application")

      view |> element("#discovery-collect-button") |> render_click()
      refute has_element?(view, "#discovery-collect-button")
      assert has_element?(view, "#discovery-collect", "running for 2 domains")
      render_click(view, "collect_clues")

      expected = for id <- [loose, stale], check <- ["dnsx", "httpx"], do: {id, check}
      assert queued() == Enum.sort(expected)
      assert length(Ravner.Repo.all(Oban.Job)) == 4
    end

    test "covers only the chosen company", %{conn: conn, admin: admin, org: org} do
      view = open_queue_only(conn, admin, ~p"/ownership/discovery?company=#{org.id}")
      refute has_element?(view, "#discovery-collect")
      render_click(view, "collect_clues")

      assert queued() == []
    end

    test "a viewer cannot start checks", %{conn: conn} do
      view = open_queue_only(conn, user_fixture(%{role: :viewer}), ~p"/ownership/discovery")
      assert render(view) =~ "loose.example.com"
      refute has_element?(view, "#discovery-collect")
      render_click(view, "collect_clues")

      assert queued() == []
    end
  end
end
