defmodule Ravner.Governance.ComplianceCoverageTest do
  use Ravner.DataCase, async: false

  import Ecto.Query

  alias Ravner.AccountsFixtures
  alias Ravner.Governance.ComplianceEvaluator
  alias Ravner.Inventory
  alias Ravner.Inventory.ProjectRepository
  alias Ravner.Repo

  # A pass means the whole population was measured. One measured item out of many is partial.

  defp repo_fixture(project_id, admin, suffix) do
    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          project_id: project_id,
          url: "https://bitbucket.org/t/cov-#{suffix}",
          provider: "bitbucket",
          external_id: "cov-#{suffix}",
          kind: "app"
        },
        actor: admin
      )

    repo
  end

  defp mark_secrets_scanned!(repo_id) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    from(r in ProjectRepository, where: r.id == ^repo_id)
    |> Repo.update_all(set: [secrets_scanned_at: now])
  end

  defp project_fixture(suffix) do
    admin = AccountsFixtures.user_fixture()
    {:ok, admin} = admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Repo.update()

    {:ok, org} =
      Inventory.create_organization(%{name: "cv-#{suffix}", slug: "cv-#{suffix}"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "cv-#{suffix}", slug: "cv-#{suffix}", organization_id: org.id},
        actor: admin
      )

    {admin, project}
  end

  test "secret leakage is partial when only some repositories were secret-scanned" do
    suffix = System.unique_integer([:positive])
    {admin, project} = project_fixture(suffix)

    scanned = repo_fixture(project.id, admin, "a-#{suffix}")
    _unscanned = repo_fixture(project.id, admin, "b-#{suffix}")
    mark_secrets_scanned!(scanned.id)

    eval = ComplianceEvaluator.evaluate("all")
    control = Enum.find(eval.controls, &(&1.id == "secret_leakage"))

    assert control.status == :partial
    refute control.status == :pass
  end

  test "secret leakage passes only when every repository was secret-scanned" do
    suffix = System.unique_integer([:positive])
    {admin, project} = project_fixture(suffix)

    repo = repo_fixture(project.id, admin, "full-#{suffix}")
    mark_secrets_scanned!(repo.id)

    eval = ComplianceEvaluator.evaluate("all")
    control = Enum.find(eval.controls, &(&1.id == "secret_leakage"))

    assert control.status == :pass
  end

  test "an empty population is not assessed, never a pass" do
    eval = ComplianceEvaluator.evaluate("all")
    control = Enum.find(eval.controls, &(&1.id == "critical_app_owners"))

    assert control.status == :not_assessed
  end
end
