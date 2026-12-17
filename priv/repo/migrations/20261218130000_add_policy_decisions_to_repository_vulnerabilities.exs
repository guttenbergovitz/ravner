defmodule Ravner.Repo.Migrations.AddPolicyDecisionsToRepositoryVulnerabilities do
  use Ecto.Migration

  # Per-finding policy outcome, so a vulnerability row can say why it is BLOCK,
  # REVIEW or ALLOW. Existing rows stay NULL: they were stored before decisions existed.
  def change do
    alter table(:project_repository_vulnerabilities) do
      add :policy_decision, :string
      add :matched_rule, :string
      add :accepted_risk, :boolean, default: false
      add :exception_id, :string
      add :decision_reasons, {:array, :string}, default: []
    end
  end
end
