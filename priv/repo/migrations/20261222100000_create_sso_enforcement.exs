defmodule Ravner.Repo.Migrations.CreateSsoEnforcement do
  use Ecto.Migration

  # Admin-set rules that require SSO login. A user is enforced when any rule matches.
  # Scope is global, a role, or a single user. Break-glass accounts are exempt.
  def change do
    create table(:sso_enforcement_rules) do
      add :scope, :string, null: false
      add :role, :string
      add :user_id, references(:users, on_delete: :delete_all)
      add :created_by_id, references(:users, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create constraint(:sso_enforcement_rules, :sso_rule_target,
             check: """
             (scope = 'global' AND role IS NULL AND user_id IS NULL) OR
             (scope = 'role' AND role IS NOT NULL AND user_id IS NULL) OR
             (scope = 'user' AND user_id IS NOT NULL AND role IS NULL)
             """
           )

    create unique_index(:sso_enforcement_rules, [:scope, :role],
             where: "scope = 'role'",
             name: :sso_rules_role_unique
           )

    create unique_index(:sso_enforcement_rules, [:user_id],
             where: "scope = 'user'",
             name: :sso_rules_user_unique
           )

    alter table(:users) do
      add :sso_break_glass, :boolean, null: false, default: false
    end
  end
end
