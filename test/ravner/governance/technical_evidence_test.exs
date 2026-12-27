defmodule Ravner.Governance.TechnicalEvidenceTest do
  use Ravner.DataCase, async: false

  alias Ravner.Accounts.SsoPolicy
  alias Ravner.AccountsFixtures
  alias Ravner.DomainsFixtures
  alias Ravner.Governance.ComplianceEvaluator
  alias Ravner.Inventory

  defp control(id), do: Enum.find(ComplianceEvaluator.evaluate().controls, &(&1.id == id))

  defp project do
    admin = AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, org} =
      Inventory.create_organization(%{name: "Acme", slug: "acme", type: :client}, actor: admin)

    {:ok, project} =
      Inventory.create_project(%{name: "Shop", slug: "shop", organization_id: org.id},
        actor: admin
      )

    {admin, org, project}
  end

  test "assigning a domain to a project through the Ash action sets the company" do
    {admin, org, project} = project()
    domain = DomainsFixtures.domain_fixture()

    updated =
      domain
      |> Ash.Changeset.for_update(:assign_project, %{project_id: project.id}, actor: admin)
      |> Ash.update!()

    assert updated.organization_id == org.id
  end

  test "SSO counts only when it is required for all users" do
    refute SsoPolicy.enforced_for_all?()
    assert control("oidc_sso").status == :partial

    {:ok, _} = SsoPolicy.create_rule(%{scope: "global"})

    assert SsoPolicy.enforced_for_all?()
  end
end

defmodule Ravner.Governance.ExternalCheckEvidenceTest do
  use Ravner.DataCase, async: false

  alias Ravner.DomainsFixtures
  alias Ravner.Governance.ComplianceEvaluator
  alias Ravner.SecurityScans

  defp controls, do: Map.new(ComplianceEvaluator.evaluate().controls, &{&1.id, &1})

  defp scan(domain, phases) do
    {:ok, scan} =
      SecurityScans.create_scan(%{
        domain_id: domain.id,
        tool: "light_scan",
        status: "completed",
        target: domain.name,
        coverage: %{"mode" => "light", "phases" => Map.new(phases, &{&1, %{"status" => "ok"}})}
      })

    scan
  end

  test "a scan that did not run the check is not a clean result" do
    scan(DomainsFixtures.domain_fixture(), ["curated_probes"])

    assert controls()["mail_spoofing"].status == :not_assessed
    assert controls()["disclosure_channel"].status == :not_assessed
  end

  test "results come from the scans that ran the check" do
    domain = DomainsFixtures.domain_fixture()
    scan = scan(domain, ["mail", "security_txt"])

    {:ok, _} =
      SecurityScans.create_finding(%{
        security_scan_id: scan.id,
        severity: "medium",
        title: "No SPF record",
        target: domain.name,
        detail: %{"source" => "mail_audit", "check" => "spf"}
      })

    assert controls()["mail_spoofing"].status == :fail
    assert controls()["disclosure_channel"].status == :pass
  end
end
