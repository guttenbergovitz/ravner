defmodule Ravner.Governance.VersionActorTest do
  use Ravner.DataCase, async: true

  alias Ravner.Accounts.User
  alias Ravner.Governance.VersionActor
  alias Ravner.Inventory.Application

  # The global change is wired into the version resource by the mixin, so the
  # tests go through its real `:create` action.
  defp version_changeset(actor) do
    Application.Version
    |> Ash.Changeset.for_create(:create, %{}, actor: actor)
  end

  describe "change/3" do
    test "records the id of a user actor" do
      changeset = version_changeset(%User{id: 42, role: :admin})

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == 42
    end

    test "records the id of a scope-shaped actor" do
      changeset = version_changeset(%{user: %User{id: 7}})

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == 7
    end

    test "keeps the id of virtual service actors" do
      changeset = version_changeset(%User{id: 0, role: :admin})

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == 0
    end

    test "records nil for the anonymous system actor" do
      changeset = version_changeset(Ravner.Governance.AshRunner.system_actor())

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == nil
    end
  end

  describe "label/1" do
    test "prefers the email of the loaded actor" do
      assert VersionActor.label(%{actor_id: 1, actor: %{email: "admin@example.com"}}) ==
               "admin@example.com"

      # `Ravner.Accounts.UserResource` stores emails as case-insensitive strings.
      assert VersionActor.label(%{
               actor_id: 1,
               actor: %{email: Ash.CiString.new("J@Example.com")}
             }) ==
               "J@Example.com"
    end

    test "falls back to the recorded id for deleted users" do
      assert VersionActor.label(%{actor_id: 12, actor: nil}) == "User #12"
      assert VersionActor.label(%{actor_id: 12, actor: %Ash.NotLoaded{}}) == "User #12"
    end

    test "names the virtual API and MCP service actors" do
      assert VersionActor.label(%{actor_id: 0, actor: nil}) == "API / MCP service"
    end

    test "labels versions without an actor as system" do
      assert VersionActor.label(%{actor_id: nil, actor: nil}) == "System"
    end
  end
end
