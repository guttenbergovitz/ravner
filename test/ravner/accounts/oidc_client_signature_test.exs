defmodule Ravner.Accounts.OidcClientSignatureTest do
  use ExUnit.Case, async: true

  alias Ravner.Accounts.OidcClient
  alias Ravner.OidcTestKeys

  @issuer "https://idp.example/tenant"
  @client_id "client-123"
  @nonce "nonce-xyz"
  @doc_ %{"issuer" => @issuer, "jwks_uri" => "https://idp.example/keys"}

  defp claims(extra \\ %{}) do
    Map.merge(
      %{
        "iss" => @issuer,
        "aud" => @client_id,
        "exp" => System.system_time(:second) + 3600,
        "nonce" => @nonce,
        "email" => "jan@corp.example"
      },
      extra
    )
  end

  defp validate(token, jwks, doc \\ @doc_) do
    OidcClient.decode_and_validate_id_token(token, doc, @client_id, @nonce,
      req_options: OidcTestKeys.jwks_req_options(jwks)
    )
  end

  for alg <- ["RS256", "ES256"] do
    test "accepts a valid #{alg} token signed by a JWKS key" do
      {key, jwk} = OidcTestKeys.generate(unquote(alg), "k1")
      token = OidcTestKeys.sign(claims(), unquote(alg), "k1", key)
      assert {:ok, %{"email" => "jan@corp.example"}} = validate(token, [jwk])
    end

    test "rejects a #{alg} token whose payload was changed after signing" do
      {key, jwk} = OidcTestKeys.generate(unquote(alg), "k1")
      [h, _p, s] = String.split(OidcTestKeys.sign(claims(), unquote(alg), "k1", key), ".")

      forged =
        Base.url_encode64(Jason.encode!(claims(%{"email" => "admin@corp.example"})),
          padding: false
        )

      assert {:error, :invalid_signature} = validate(Enum.join([h, forged, s], "."), [jwk])
    end
  end

  test "rejects a token signed by a key that is not in the JWKS" do
    {_key, jwk} = OidcTestKeys.generate("RS256", "k1")
    {other_key, _} = OidcTestKeys.generate("RS256", "k1")
    token = OidcTestKeys.sign(claims(), "RS256", "k1", other_key)
    assert {:error, :invalid_signature} = validate(token, [jwk])
  end

  test "rejects an unknown kid" do
    {key, jwk} = OidcTestKeys.generate("RS256", "k1")
    token = OidcTestKeys.sign(claims(), "RS256", "other", key)
    assert {:error, :signing_key_not_found} = validate(token, [jwk])
  end

  test "rejects alg none and HMAC tokens" do
    {_key, jwk} = OidcTestKeys.generate("RS256", "k1")
    payload = Base.url_encode64(Jason.encode!(claims()), padding: false)

    for alg <- ["none", "HS256"] do
      header = Base.url_encode64(Jason.encode!(%{"alg" => alg, "kid" => "k1"}), padding: false)
      assert {:error, :unsupported_alg} = validate("#{header}.#{payload}.c2ln", [jwk])
    end
  end

  test "rejects a placeholder signature" do
    {_key, jwk} = OidcTestKeys.generate("RS256", "k1")
    header = Base.url_encode64(Jason.encode!(%{"alg" => "RS256", "kid" => "k1"}), padding: false)
    payload = Base.url_encode64(Jason.encode!(claims()), padding: false)
    assert {:error, _} = validate("#{header}.#{payload}.sig", [jwk])
  end

  test "rejects a token when the discovery document has no jwks_uri" do
    {key, jwk} = OidcTestKeys.generate("RS256", "k1")
    token = OidcTestKeys.sign(claims(), "RS256", "k1", key)
    assert {:error, :missing_jwks_uri} = validate(token, [jwk], %{"issuer" => @issuer})
  end

  test "requires azp to be this client when there are several audiences" do
    {key, jwk} = OidcTestKeys.generate("RS256", "k1")
    multi = claims(%{"aud" => [@client_id, "other-client"]})

    assert {:error, :authorized_party_mismatch} =
             validate(OidcTestKeys.sign(multi, "RS256", "k1", key), [jwk])

    assert {:ok, _} =
             validate(OidcTestKeys.sign(Map.put(multi, "azp", @client_id), "RS256", "k1", key), [
               jwk
             ])
  end

  test "still enforces claim checks after a valid signature" do
    {key, jwk} = OidcTestKeys.generate("RS256", "k1")

    assert {:error, :issuer_mismatch} =
             validate(
               OidcTestKeys.sign(claims(%{"iss" => "https://evil.example"}), "RS256", "k1", key),
               [jwk]
             )

    assert {:error, :token_expired} =
             validate(OidcTestKeys.sign(claims(%{"exp" => 1}), "RS256", "k1", key), [jwk])

    assert {:error, :nonce_mismatch} =
             validate(OidcTestKeys.sign(claims(%{"nonce" => "replayed"}), "RS256", "k1", key), [
               jwk
             ])
  end
end
