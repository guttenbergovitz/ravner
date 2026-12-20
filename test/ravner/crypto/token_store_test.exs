defmodule Ravner.Crypto.TokenStoreTest do
  use Ravner.DataCase, async: false

  alias Ravner.Crypto.{Backfill, Keyring, TokenStore}
  alias Ravner.Integrations.VcsIntegration
  alias Ravner.Repo

  @env "RAVNER_ENCRYPTION_KEY"

  setup do
    previous = System.get_env(@env)
    System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))

    on_exit(fn ->
      if previous, do: System.put_env(@env, previous), else: System.delete_env(@env)
    end)

    :ok
  end

  defp insert_integration(token, attrs \\ %{}) do
    Repo.insert!(
      struct(
        VcsIntegration,
        Map.merge(
          %{
            name: "ts-#{System.unique_integer([:positive])}",
            provider: "gitlab",
            workspace: "ws-#{System.unique_integer([:positive])}",
            token_type: "workspace",
            token: token,
            active: true
          },
          attrs
        )
      )
    )
  end

  test "without a key the plaintext token is read, exactly as before" do
    System.delete_env(@env)
    integration = insert_integration("plain-token")

    assert TokenStore.read(integration) == "plain-token"
  end

  test "with a key and an encrypted copy the encrypted value is used" do
    :ok = Keyring.ensure_active_dek()
    integration = insert_integration("old-plain")

    {:ok, enc} = Keyring.encrypt("new-token")
    integration = %{integration | token_enc: enc}

    assert TokenStore.read(integration) == "new-token"
  end

  test "an encrypted copy that cannot be decrypted falls back to the plaintext copy" do
    :ok = Keyring.ensure_active_dek()
    integration = %{insert_integration("still-plain") | token_enc: <<1, 2, 3>>}

    assert TokenStore.read(integration) == "still-plain"
  end

  test "a write with a key stores the encrypted copy as well" do
    :ok = Keyring.ensure_active_dek()

    changeset =
      VcsIntegration.changeset(%VcsIntegration{}, %{
        name: "w",
        provider: "gitlab",
        workspace: "w-#{System.unique_integer([:positive])}",
        token: "written-token"
      })

    assert {:ok, saved} = Repo.insert(changeset)
    assert is_binary(saved.token_enc)
    assert {:ok, "written-token"} = Keyring.decrypt(saved.token_enc)
  end

  test "a write without a key changes nothing" do
    System.delete_env(@env)

    changeset =
      VcsIntegration.changeset(%VcsIntegration{}, %{
        name: "w",
        provider: "gitlab",
        workspace: "w-#{System.unique_integer([:positive])}",
        token: "written-token"
      })

    assert {:ok, saved} = Repo.insert(changeset)
    assert saved.token == "written-token"
    assert is_nil(saved.token_enc)
  end

  describe "status" do
    test "no tokens" do
      assert TokenStore.status() == :no_tokens
    end

    test "tokens but no key" do
      System.delete_env(@env)
      insert_integration("t")

      assert TokenStore.status() == :not_configured
    end

    test "key set, tokens not yet backfilled" do
      :ok = Keyring.ensure_active_dek()
      insert_integration("t")

      assert TokenStore.status() == :backfill_pending
    end

    test "key set and every token encrypted" do
      :ok = Keyring.ensure_active_dek()
      insert_integration("t")
      {:ok, _} = Backfill.run()

      assert TokenStore.status() == :encrypted
    end
  end
end
