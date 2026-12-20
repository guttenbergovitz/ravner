defmodule Ravner.ReleaseTest do
  use Ravner.DataCase, async: false

  alias Ravner.Crypto.Keyring
  alias Ravner.Integrations.VcsIntegration
  alias Ravner.Release
  alias Ravner.Repo

  @env "RAVNER_ENCRYPTION_KEY"

  setup do
    previous = System.get_env(@env)

    on_exit(fn ->
      if previous, do: System.put_env(@env, previous), else: System.delete_env(@env)
    end)

    :ok
  end

  defp insert_token(token) do
    Repo.insert!(%VcsIntegration{
      name: "rel-#{System.unique_integer([:positive])}",
      provider: "gitlab",
      workspace: "ws-#{System.unique_integer([:positive])}",
      token_type: "workspace",
      token: token,
      active: true
    })
  end

  test "backfill creates the data key when missing and encrypts existing tokens" do
    System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))
    integration = insert_token("release-token")

    assert :ok = Release.backfill_tokens()

    reloaded = Repo.get!(VcsIntegration, integration.id)
    assert is_binary(reloaded.token_enc)
    assert {:ok, "release-token"} = Keyring.decrypt(reloaded.token_enc)
  end

  test "backfill is re-runnable and leaves the plaintext column in place" do
    System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))
    integration = insert_token("again")

    assert :ok = Release.backfill_tokens()
    assert :ok = Release.backfill_tokens()

    reloaded = Repo.get!(VcsIntegration, integration.id)
    assert reloaded.token == "again"
    assert {:ok, "again"} = Keyring.decrypt(reloaded.token_enc)
  end

  test "backfill without the master key raises a clear error" do
    System.delete_env(@env)
    insert_token("no-key")

    assert_raise RuntimeError, ~r/RAVNER_ENCRYPTION_KEY is missing/, fn ->
      Release.backfill_tokens()
    end
  end

  test "a data key that cannot be unwrapped with the current master key is refused, not crashed" do
    System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))
    insert_token("wrong-master")
    assert :ok = Release.backfill_tokens()

    System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))

    assert_raise RuntimeError, ~r/token backfill refused/, fn ->
      Release.backfill_tokens()
    end
  end
end
