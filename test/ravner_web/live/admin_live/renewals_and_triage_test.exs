defmodule RavnerWeb.AdminLive.RenewalsAndTriageTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.{AccountsFixtures, Domains}

  setup %{conn: conn} do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    {:ok, apex} =
      Domains.create_domain(%{name: "renew.example", lifecycle_state: :active}, actor: admin)

    {:ok, retired} =
      Domains.create_domain(%{name: "old-renew.example", lifecycle_state: :deprecated},
        actor: admin
      )

    {:ok, _} =
      Domains.upsert_domain_metadata(apex.id, %{
        ssl_issuer: "Let's Encrypt",
        ssl_valid_from: DateTime.add(now, -80 * 86_400, :second),
        ssl_valid_until: DateTime.add(now, 10 * 86_400, :second),
        ssl_days_remaining: 10,
        registrar: "Cloudflare Registrar",
        registration_date: DateTime.add(now, -340 * 86_400, :second),
        expiration_date: DateTime.add(now, 25 * 86_400, :second)
      })

    {:ok, _} =
      Domains.upsert_domain_metadata(retired.id, %{
        ssl_issuer: "Let's Encrypt",
        ssl_valid_until: DateTime.add(now, -2 * 86_400, :second),
        registrar: "OldReg",
        expiration_date: DateTime.add(now, 5 * 86_400, :second)
      })

    %{conn: log_in_user(conn, admin), apex: apex, retired: retired}
  end

  test "renders Unified Renewal Calendar (/admin/renewals) combining SSL and WHOIS and excluding retired domains",
       %{conn: conn, apex: apex, retired: retired} do
    {:ok, view, _html} = live(conn, ~p"/admin/renewals")

    assert has_element?(view, "#admin-sidebar")
    assert has_element?(view, "#renewal-row-ssl-#{apex.id}")
    assert has_element?(view, "#renewal-row-whois-#{apex.id}")
    refute has_element?(view, "#renewal-row-ssl-#{retired.id}")
    refute has_element?(view, "#renewal-row-whois-#{retired.id}")

    view |> element("#renewal-kind-ssl") |> render_click()
    assert has_element?(view, "#renewal-row-ssl-#{apex.id}")
    refute has_element?(view, "#renewal-row-whois-#{apex.id}")
  end

  test "renders /admin/domain-registrations in admin_shell with inline Deprecate", %{
    conn: conn,
    apex: apex,
    retired: retired
  } do
    {:ok, view, _html} = live(conn, ~p"/admin/domain-registrations")

    assert has_element?(view, "#admin-sidebar")
    assert has_element?(view, "#reg-row-#{apex.id}")
    refute has_element?(view, "#reg-row-#{retired.id}")

    view |> element("#btn-deprecate-reg-#{apex.id}") |> render_click()
    refute has_element?(view, "#reg-row-#{apex.id}")
    assert Domains.get_domain!(apex.id).lifecycle_state == :deprecated
  end

  test "renders /admin/breach-findings inside admin_shell", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/admin/breach-findings")
    assert has_element?(view, "#admin-sidebar")
    assert has_element?(view, "#breach-search-input")
  end
end
