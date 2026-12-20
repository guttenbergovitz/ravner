defmodule Ravner.Accounts.SsoRule do
  @moduledoc """
  A rule that requires SSO login for matching users. Scope is `global`, `role`
  (with a role name) or `user` (with a user id). Only one rule per role and per
  user exists.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @scopes ~w(global role user)

  schema "sso_enforcement_rules" do
    field :scope, :string
    field :role, :string
    belongs_to :user, Ravner.Accounts.User
    belongs_to :created_by, Ravner.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @type t :: %__MODULE__{}

  @doc false
  def changeset(rule, attrs) do
    rule
    |> cast(attrs, [:scope, :role, :user_id, :created_by_id])
    |> validate_required([:scope])
    |> validate_inclusion(:scope, @scopes)
    |> validate_target()
    |> unique_constraint([:scope, :role], name: :sso_rules_role_unique)
    |> unique_constraint(:user_id, name: :sso_rules_user_unique)
    |> check_constraint(:scope, name: :sso_rule_target)
  end

  defp validate_target(changeset) do
    case get_field(changeset, :scope) do
      "global" -> changeset
      "role" -> validate_required(changeset, [:role])
      "user" -> validate_required(changeset, [:user_id])
      _ -> changeset
    end
  end
end
