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

  test "a write with a key stores only the encrypted value, creating the data key" do
    changeset =
      VcsIntegration.changeset(%VcsIntegration{}, %{
        name: "w",
        provider: "gitlab",
        workspace: "w-#{System.unique_integer([:positive])}",
        token: "written-token"
      })

    assert {:ok, saved} = Repo.insert(changeset)
    assert is_nil(saved.token)
    assert {:ok, "written-token"} = Keyring.decrypt(saved.token_enc)
  end

  test "building a form changeset does not swallow the typed token" do
    changeset = VcsIntegration.changeset(%VcsIntegration{}, %{"token" => "typed"})

    assert Ecto.Changeset.get_field(changeset, :token) == "typed"
  end

  test "a new token replaces the old one on an existing integration" do
    System.delete_env(@env)
    integration = insert_integration("old")

    {:ok, saved} = Ravner.Integrations.VCS.update_integration(integration, %{"token" => "new"})

    assert TokenStore.read(Repo.get!(VcsIntegration, saved.id)) == "new"
  end

  test "a blank token keeps the stored one" do
    integration = insert_integration("kept")

    {:ok, saved} =
      Ravner.Integrations.VCS.update_integration(integration, %{"token" => "", "name" => "n"})

    assert TokenStore.read(Repo.get!(VcsIntegration, saved.id)) == "kept"
  end

  test "replacing a token without a key drops the stale encrypted copy" do
    {:ok, integration} =
      Ravner.Integrations.VCS.create_integration(%{
        "name" => "s",
        "provider" => "gitlab",
        "workspace" => "s-#{System.unique_integer([:positive])}",
        "token" => "first"
      })

    key = System.get_env(@env)
    System.delete_env(@env)
    {:ok, _} = Ravner.Integrations.VCS.update_integration(integration, %{"token" => "second"})
    System.put_env(@env, key)

    assert TokenStore.read(Repo.get!(VcsIntegration, integration.id)) == "second"
  end

  describe "encrypt_stored" do
    test "encrypts and removes the plaintext" do
      integration = insert_integration("plain")

      assert :ok = TokenStore.encrypt_stored(integration)

      reloaded = Repo.get!(VcsIntegration, integration.id)
      assert is_nil(reloaded.token)
      assert TokenStore.read(reloaded) == "plain"
      assert TokenStore.token_state(reloaded) == :encrypted
    end

    test "keeps the plaintext without a key" do
      System.delete_env(@env)
      integration = insert_integration("plain")

      assert {:error, :missing} = TokenStore.encrypt_stored(integration)
      assert Repo.get!(VcsIntegration, integration.id).token == "plain"
    end

    test "keeps the plaintext when the key does not match the data key" do
      :ok = Keyring.ensure_active_dek()
      integration = insert_integration("plain")
      System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))

      assert {:error, :mismatch} = TokenStore.encrypt_stored(integration)
      assert Repo.get!(VcsIntegration, integration.id).token == "plain"
    end

    test "an encrypted token is unreadable without its key, and offers no credentials" do
      integration = insert_integration("plain", %{provider: "gitlab"})
      :ok = TokenStore.encrypt_stored(integration)
      System.delete_env(@env)

      reloaded = Repo.get!(VcsIntegration, integration.id)
      assert TokenStore.token_state(reloaded) == :unreadable
      assert TokenStore.status() == :unreadable
      assert Ravner.Integrations.VCS.resolve_credentials("gitlab") == nil
    end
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

    test "key set but nothing encrypted yet, even before a data key exists" do
      insert_integration("t")

      assert TokenStore.status() == :plaintext_stored
    end

    test "an encrypted copy next to the plaintext is still plaintext" do
      :ok = Keyring.ensure_active_dek()
      insert_integration("t")
      {:ok, _} = Backfill.run()

      assert TokenStore.status() == :plaintext_stored
    end

    test "every token encrypted and no plaintext left" do
      :ok = TokenStore.encrypt_stored(insert_integration("t"))

      assert TokenStore.status() == :encrypted
    end

    test "a key of the wrong shape is reported as such" do
      insert_integration("t")
      System.put_env(@env, "not-a-key")

      assert TokenStore.status() == :invalid_key
    end
  end
end
