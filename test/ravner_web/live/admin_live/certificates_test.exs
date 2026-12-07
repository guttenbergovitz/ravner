defmodule RavnerWeb.AdminLive.CertificatesTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.{AccountsFixtures, Domains, Inventory}

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    expired_at = DateTime.add(now, -5 * 86_400, :second)
    healthy_at = DateTime.add(now, 60 * 86_400, :second)

    {:ok, apex} =
      Domains.create_domain(%{name: "acme.example", lifecycle_state: :active}, actor: admin)

    {:ok, www} =
      Domains.create_domain(
        %{name: "www.acme.example", parent_domain_id: apex.id, lifecycle_state: :active},
        actor: admin
      )

    {:ok, priority_sub} =
      Domains.create_domain(
        %{name: "api.acme.example", parent_domain_id: apex.id, lifecycle_state: :priority},
        actor: admin
      )

    {:ok, mx_sub} =
      Domains.create_domain(
        %{name: "mx.acme.example", parent_domain_id: apex.id, lifecycle_state: :active},
        actor: admin
      )

    {:ok, deprecated_apex} =
      Domains.create_domain(
        %{name: "old.acme.example", lifecycle_state: :deprecated},
        actor: admin
      )

    for {dom, valid_until, days} <- [
          {apex, expired_at, -5},
          {www, healthy_at, 60},
          {priority_sub, expired_at, -5},
          {mx_sub, expired_at, -5},
          {deprecated_apex, expired_at, -5}
        ] do
      {:ok, _} =
        Domains.upsert_domain_metadata(dom.id, %{
          ssl_issuer: "Let's Encrypt",
          ssl_valid_from: DateTime.add(now, -90 * 86_400, :second),
          ssl_valid_until: valid_until,
          ssl_days_remaining: days
        })
    end

    %{
      conn: log_in_user(conn, admin),
      admin: admin,
      apex: apex,
      www: www,
      priority_sub: priority_sub,
      mx_sub: mx_sub,
      deprecated_apex: deprecated_apex
    }
  end

  test "defaults to Primary (Apex, www & Priority) operational domains and supports inline Deprecate",
       %{
         conn: conn,
         apex: apex,
         www: www,
         priority_sub: priority_sub,
         mx_sub: mx_sub,
         deprecated_apex: deprecated_apex
       } do
    {:ok, view, _html} = live(conn, ~p"/admin/certificates")

    assert has_element?(view, "#admin-sidebar")
    assert has_element?(view, "#cert-row-#{apex.id}")
    assert has_element?(view, "#cert-row-#{www.id}")
    assert has_element?(view, "#cert-row-#{priority_sub.id}")
    refute has_element?(view, "#cert-row-#{mx_sub.id}")
    refute has_element?(view, "#cert-row-#{deprecated_apex.id}")

    # Switching to Subdomains reveals mx.acme.example
    view |> element("#cert-scope-subdomains") |> render_click()
    assert has_element?(view, "#cert-row-#{mx_sub.id}")
    refute has_element?(view, "#cert-row-#{apex.id}")

    # 1-click Deprecate immediately retires mx.acme.example
    view |> element("#btn-deprecate-cert-#{mx_sub.id}") |> render_click()
    refute has_element?(view, "#cert-row-#{mx_sub.id}")
    assert Domains.get_domain!(mx_sub.id).lifecycle_state == :deprecated

    # Toggle Include retired reveals deprecated domains
    view |> element("#cert-scope-all") |> render_click()
    view |> element("#cert-toggle-retired") |> render_click()
    assert has_element?(view, "#cert-row-#{deprecated_apex.id}")
    assert has_element?(view, "#cert-row-#{mx_sub.id}")
  end

  test "filters expired/expiring certs via ?status=attention and excludes noise from Dashboard SSL stats",
       %{conn: conn, admin: admin, apex: apex, www: www} do
    {:ok, _app} =
      Inventory.create_application(
        %{
          name: "Flagship Store",
          slug: "flagship-store",
          app_type: "storefront",
          criticality: "mission_critical"
        },
        actor: admin
      )

    {:ok, view, _html} = live(conn, ~p"/admin/certificates?status=attention")
    assert has_element?(view, "#cert-row-#{apex.id}")
    refute has_element?(view, "#cert-row-#{www.id}")

    # DashboardStats excludes mx_sub and deprecated_apex (only apex + priority_sub are expired)
    stats = Domains.dashboard_stats()
    assert stats.ssl.expired == 2

    # Dashboard renders Action Center and Critical Applications panel
    {:ok, dash_view, _html} = live(conn, ~p"/dashboard")
    rendered = render_async(dash_view, 2_000)
    assert rendered =~ "dashboard-action-center"
    assert rendered =~ "Flagship Store"
    assert rendered =~ "Missing Tech Owner"
  end
end
