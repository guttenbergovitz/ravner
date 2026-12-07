defmodule RavnerWeb.DomainLive.SecurityReportRepoWiringTest do
  use RavnerWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ravner.AccountsFixtures

  alias Ravner.Domains
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.Scans.{ProjectRepositorySecret, ProjectRepositoryVulnerability}

  setup %{conn: conn} do
    admin = user_fixture(%{role: :admin})
    {:ok, brand} = Inventory.create_brand(%{name: "Sec Brand", slug: "sec-brand"}, actor: admin)

    {:ok, org} =
      Inventory.create_organization(
        %{name: "Sec Org", slug: "sec-org", brand_id: brand.id},
        actor: admin
      )

    {:ok, project} =
      Inventory.create_project(
        %{name: "Sec Project", slug: "sec-project", organization_id: org.id},
        actor: admin
      )

    {:ok, app} =
      Inventory.create_application(
        %{name: "Storelocator", slug: "storelocator-sec", app_type: :web, project_id: project.id},
        actor: admin
      )

    {:ok, domain} =
      Domains.create_domain(
        %{
          name: "locator.sec-brand.example",
          lifecycle_state: :active,
          project_id: project.id,
          application_id: app.id
        },
        actor: admin
      )

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          url: "https://github.com/acme/storelocator-sec",
          kind: "app",
          provider: "github",
          project_id: project.id
        },
        actor: admin
      )

    {:ok, _} = Inventory.link_application_repository(app.id, repo.id, actor: admin)

    %{conn: log_in_user(conn, admin), domain: domain, repo: repo}
  end

  test "displays live vulnerabilities and secrets from Application-linked repository without scan_findings duplication",
       %{conn: conn, domain: domain, repo: repo} do
    %ProjectRepositoryVulnerability{}
    |> ProjectRepositoryVulnerability.changeset(%{
      project_repository_id: repo.id,
      ecosystem: "npm",
      package_name: "lodash",
      package_version: "4.17.15",
      cve_id: "CVE-2020-8203",
      osv_id: "GHSA-p6mc-m468-83gw",
      severity: "high",
      summary: "Prototype pollution in lodash",
      manifest_file: "package-lock.json"
    })
    |> Repo.insert!()

    %ProjectRepositorySecret{}
    |> ProjectRepositorySecret.changeset(%{
      project_repository_id: repo.id,
      file_path: "config/secrets.env",
      line_number: 12,
      rule_id: "aws-access-key",
      rule_name: "AWS Access Key",
      masked_value: "AKIA****XXXX",
      fingerprint_sha256: "abc123fingerprint",
      severity: "critical",
      status: "active"
    })
    |> Repo.insert!()

    {:ok, view, html} = live(conn, ~p"/domains/#{domain.id}/security")

    assert html =~ "CVE-2020-8203"
    assert html =~ "lodash"
    assert html =~ "AWS Access Key"
    assert html =~ "config/secrets.env:12"

    # Clicking a live repo finding opens the detail modal cleanly (string id)
    view
    |> element("[id^='finding-repo-vuln-']")
    |> render_click()

    assert render(view) =~ "Prototype pollution in lodash"
  end
end
