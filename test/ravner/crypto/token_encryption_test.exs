defmodule Ravner.Crypto.TokenEncryptionTest do
  use Ravner.DataCase, async: false

  alias Ravner.Crypto.{Backfill, Cipher, Keyring}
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

  test "cipher round-trips and the output hides the plaintext" do
    dek = :crypto.strong_rand_bytes(32)
    enc = Cipher.encrypt("glpat-secret-token", dek)

    refute enc =~ "glpat-secret-token"
    assert {:ok, "glpat-secret-token"} = Cipher.decrypt(enc, dek)
  end

  test "cipher refuses a value under another key" do
    enc = Cipher.encrypt("x", :crypto.strong_rand_bytes(32))

    assert {:error, :decrypt_failed} = Cipher.decrypt(enc, :crypto.strong_rand_bytes(32))
  end

  test "without a master key there is no data key and nothing is encrypted" do
    System.delete_env(@env)

    assert {:error, :no_key} = Keyring.active_dek()
    assert {:error, :no_key} = Keyring.encrypt("x")
    assert {:error, :no_key} = Backfill.run()
  end

  test "the first data key is created once and is then reused" do
    assert :ok = Keyring.ensure_active_dek()
    assert {:error, :already_exists} = Keyring.ensure_active_dek()

    {:ok, dek} = Keyring.active_dek()
    assert byte_size(dek) == 32
  end

  test "the stored key is wrapped, not the raw data key" do
    :ok = Keyring.ensure_active_dek()
    {:ok, dek} = Keyring.active_dek()

    stored = Repo.one!(Ravner.Crypto.Keyring.Key)
    refute stored.wrapped_key == dek
    refute stored.wrapped_key =~ dek
  end

  test "backfill copies the plaintext token into the encrypted column and is re-runnable" do
    :ok = Keyring.ensure_active_dek()
    integration = insert_integration("glpat-abc")

    assert {:ok, %{encrypted: 1}} = Backfill.run()
    assert {:ok, %{encrypted: 0}} = Backfill.run()

    reloaded = Repo.get!(VcsIntegration, integration.id)
    assert reloaded.token == "glpat-abc"
    assert {:ok, "glpat-abc"} = Keyring.decrypt(reloaded.token_enc)
  end

  defp insert_integration(token) do
    Repo.insert!(%VcsIntegration{
      name: "enc-#{System.unique_integer([:positive])}",
      provider: "gitlab",
      workspace: "ws",
      token_type: "workspace",
      token: token,
      active: true
    })
  end
end
