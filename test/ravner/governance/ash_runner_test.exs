defmodule Ravner.Governance.AshRunnerTest do
  use Ravner.DataCase, async: true

  alias Ravner.Governance.AshRunner

  describe "system_actor/0 and auth_opts/1" do
    test "returns canonical admin system actor by default" do
      assert AshRunner.system_actor() == %{role: :admin}
      assert AshRunner.auth_opts() == [actor: %{role: :admin}]
      assert AshRunner.auth_opts(nil) == [actor: %{role: :admin}]
      assert AshRunner.auth_opts([]) == [actor: %{role: :admin}]
      assert AshRunner.auth_opts(actor: nil) == [actor: %{role: :admin}]
    end

    test "preserves explicit actor when provided" do
      actor = %{id: 42, role: :viewer}
      assert AshRunner.auth_opts(actor) == [actor: actor]
      assert AshRunner.auth_opts(actor: actor) == [actor: actor]
    end
  end

  describe "execute/6" do
    test "returns invalid fallback changeset without invoking Ash" do
      invalid_cs =
        {%Ravner.Inventory.Brand{}, %{name: :string}}
        |> Ecto.Changeset.cast(%{}, [:name])
        |> Ecto.Changeset.validate_required([:name])

      assert {:error, ^invalid_cs} =
               AshRunner.execute(Ravner.Inventory.Brand, :create, %{}, [], invalid_cs)
    end
  end
end
