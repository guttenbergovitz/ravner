defmodule Ravner.Accounts.SsoPolicy do
  @moduledoc """
  Decides whether a user must log in through SSO instead of a password.

  SSO is optional by default. A user is enforced when any rule matches them.
  Break-glass accounts are never enforced, so a broken identity provider cannot
  lock the whole organization out. Tokens (API, MCP, metrics) are not affected.
  """

  import Ecto.Query, warn: false

  alias Ravner.Accounts.{SsoRule, User}
  alias Ravner.Repo

  @doc "True when the user must sign in through SSO and may not use a password."
  @spec enforced?(User.t()) :: boolean()
  def enforced?(%User{sso_break_glass: true}), do: false

  def enforced?(%User{} = user) do
    SsoRule
    |> where(
      [r],
      r.scope == "global" or
        (r.scope == "role" and r.role == ^to_string(user.role)) or
        (r.scope == "user" and r.user_id == ^user.id)
    )
    |> Repo.exists?()
  end

  @doc "True when a rule requires SSO for every user."
  @spec enforced_for_all?() :: boolean()
  def enforced_for_all?, do: Repo.exists?(where(SsoRule, [r], r.scope == "global"))

  @doc "Creates a rule. Returns `{:ok, rule}` or `{:error, changeset}`."
  @spec create_rule(map()) :: {:ok, SsoRule.t()} | {:error, Ecto.Changeset.t()}
  def create_rule(attrs) do
    %SsoRule{}
    |> SsoRule.changeset(attrs)
    |> Repo.insert()
  end

  @doc "Deletes a rule by id."
  @spec delete_rule(integer()) :: {:ok, SsoRule.t()} | {:error, :not_found}
  def delete_rule(id) do
    case Repo.get(SsoRule, id) do
      nil -> {:error, :not_found}
      rule -> Repo.delete(rule)
    end
  end
end
