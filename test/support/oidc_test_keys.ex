defmodule Ravner.OidcTestKeys do
  @moduledoc """
  Generates throwaway RSA and EC signing keys and signs ID tokens for OIDC tests,
  so tests exercise real signature verification instead of placeholder signatures.
  """

  @doc "Returns `{private_key, public_jwk}` for the given algorithm."
  def generate("RS256", kid) do
    key = :public_key.generate_key({:rsa, 2048, 65_537})
    {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = key

    jwk = %{
      "kty" => "RSA",
      "kid" => kid,
      "use" => "sig",
      "alg" => "RS256",
      "n" => b64(:binary.encode_unsigned(n)),
      "e" => b64(:binary.encode_unsigned(e))
    }

    {key, jwk}
  end

  def generate("ES256", kid) do
    {<<4, x::binary-size(32), y::binary-size(32)>>, priv} =
      :crypto.generate_key(:ecdh, :secp256r1)

    jwk = %{
      "kty" => "EC",
      "kid" => kid,
      "use" => "sig",
      "crv" => "P-256",
      "x" => b64(x),
      "y" => b64(y)
    }

    {priv, jwk}
  end

  @doc "Signs `claims` as a compact JWS with `alg` and `kid` in the header."
  def sign(claims, alg, kid, key) do
    header = b64(Jason.encode!(%{"alg" => alg, "kid" => kid, "typ" => "JWT"}))
    payload = b64(Jason.encode!(claims))
    input = header <> "." <> payload
    input <> "." <> b64(signature(alg, input, key))
  end

  @doc "A `req_options` keyword that serves `jwks` from any URL."
  def jwks_req_options(jwks) do
    [plug: fn conn -> Req.Test.json(conn, %{"keys" => jwks}) end]
  end

  defp signature("RS256", input, key), do: :public_key.sign(input, :sha256, key)

  defp signature("ES256", input, priv) do
    der = :crypto.sign(:ecdsa, :sha256, input, [priv, :secp256r1])
    {:"ECDSA-Sig-Value", r, s} = :public_key.der_decode(:"ECDSA-Sig-Value", der)
    <<r::unsigned-big-integer-size(256), s::unsigned-big-integer-size(256)>>
  end

  defp b64(bin), do: Base.url_encode64(bin, padding: false)
end
