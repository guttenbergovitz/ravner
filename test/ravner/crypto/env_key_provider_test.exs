defmodule Ravner.Crypto.KeyProvider.EnvTest do
  use ExUnit.Case, async: false

  alias Ravner.Crypto.KeyProvider.Env

  @env "RAVNER_ENCRYPTION_KEY"

  setup do
    previous = System.get_env(@env)
    System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))

    on_exit(fn ->
      if previous, do: System.put_env(@env, previous), else: System.delete_env(@env)
    end)

    :ok
  end

  test "a data key round-trips through wrap and unwrap" do
    dek = :crypto.strong_rand_bytes(32)

    assert {:ok, wrapped} = Env.wrap(dek)
    assert {:ok, ^dek} = Env.unwrap(wrapped)
  end

  test "wrapping is randomized: the same key wraps to a different value each time" do
    dek = :crypto.strong_rand_bytes(32)

    assert {:ok, a} = Env.wrap(dek)
    assert {:ok, b} = Env.wrap(dek)
    refute a == b
  end

  test "the wrapped value does not contain the data key" do
    dek = :crypto.strong_rand_bytes(32)
    {:ok, wrapped} = Env.wrap(dek)

    refute :binary.match(wrapped, dek) != :nomatch
  end

  test "a different master key cannot unwrap" do
    {:ok, wrapped} = Env.wrap(:crypto.strong_rand_bytes(32))

    System.put_env(@env, Base.encode64(:crypto.strong_rand_bytes(32)))

    assert {:error, :unwrap_failed} = Env.unwrap(wrapped)
  end

  test "a tampered wrapped value is rejected" do
    {:ok, <<iv::binary-12, tag::binary-16, ct::binary>>} = Env.wrap(:crypto.strong_rand_bytes(32))
    <<first, rest::binary>> = ct
    tampered = <<iv::binary, tag::binary, Bitwise.bxor(first, 1), rest::binary>>

    assert {:error, :unwrap_failed} = Env.unwrap(tampered)
  end

  test "a missing master key is an explicit error, never a default" do
    System.delete_env(@env)

    assert {:error, :missing_key} = Env.wrap(:crypto.strong_rand_bytes(32))
  end

  test "a master key of the wrong length is refused" do
    System.put_env(@env, Base.encode64("too-short"))

    assert {:error, :invalid_key} = Env.wrap(:crypto.strong_rand_bytes(32))
  end

  test "a wrong-size data key is refused" do
    assert {:error, :invalid_dek} = Env.wrap("short")
  end
end
