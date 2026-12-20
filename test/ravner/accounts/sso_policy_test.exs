defmodule Ravner.Accounts.SsoPolicyTest do
  use Ravner.DataCase, async: true

  import Ravner.AccountsFixtures

  alias Ravner.Accounts.SsoPolicy

  defp user(attrs \\ %{}), do: user_fixture(attrs)

  test "optional by default: no rule means not enforced" do
    refute SsoPolicy.enforced?(user())
  end

  test "a global rule enforces every user" do
    {:ok, _} = SsoPolicy.create_rule(%{scope: "global"})
    assert SsoPolicy.enforced?(user())
  end

  test "a role rule enforces only that role" do
    {:ok, _} = SsoPolicy.create_rule(%{scope: "role", role: "editor"})

    assert SsoPolicy.enforced?(user(%{role: :editor}))
    refute SsoPolicy.enforced?(user(%{role: :viewer}))
  end

  test "a user rule enforces only that user" do
    target = user()
    other = user()
    {:ok, _} = SsoPolicy.create_rule(%{scope: "user", user_id: target.id})

    assert SsoPolicy.enforced?(target)
    refute SsoPolicy.enforced?(other)
  end

  test "break-glass account is never enforced, even by a global rule" do
    {:ok, _} = SsoPolicy.create_rule(%{scope: "global"})
    admin = user(%{role: :admin})
    admin |> Ecto.Changeset.change(sso_break_glass: true) |> Ravner.Repo.update!()

    refute SsoPolicy.enforced?(Ravner.Repo.get!(Ravner.Accounts.User, admin.id))
  end

  test "a role rule needs a role, a user rule needs a user, global takes neither" do
    assert {:error, _} = SsoPolicy.create_rule(%{scope: "role"})
    assert {:error, _} = SsoPolicy.create_rule(%{scope: "user"})
    assert {:error, _} = SsoPolicy.create_rule(%{scope: "global", role: "editor"})
    assert {:error, _} = SsoPolicy.create_rule(%{scope: "nonsense"})
  end

  test "one role rule per role" do
    {:ok, _} = SsoPolicy.create_rule(%{scope: "role", role: "editor"})
    assert {:error, _} = SsoPolicy.create_rule(%{scope: "role", role: "editor"})
  end

  test "delete_rule removes the rule" do
    {:ok, rule} = SsoPolicy.create_rule(%{scope: "global"})
    assert {:ok, _} = SsoPolicy.delete_rule(rule.id)
    assert {:error, :not_found} = SsoPolicy.delete_rule(rule.id)
  end
end
