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
