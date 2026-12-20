defmodule Ravner.Crypto.KeyProvider do
  @moduledoc """
  Wraps and unwraps the data encryption key (DEK).

  The application never stores a raw DEK. It stores the DEK only in wrapped form, and a
  provider does the wrapping. Providers are plain modules: the core ships `Env`, which runs
  anywhere. A cloud KMS is one more module that implements this behaviour and is compiled
  in only where it is wanted, so the core carries no cloud dependency.
  """

  @doc "Stable name stored with a wrapped key, so the right provider unwraps it."
  @callback id() :: String.t()

  @doc "Encrypts a 32-byte data key under this provider's key material."
  @callback wrap(dek :: binary()) :: {:ok, binary()} | {:error, term()}

  @doc "Reverses `wrap/1`."
  @callback unwrap(wrapped :: binary()) :: {:ok, binary()} | {:error, term()}
end
