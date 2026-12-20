defmodule Ravner.Accounts.OidcClient do
  @moduledoc """
  Standards-compliant OpenID Connect (OIDC) client built on `:req` and `:crypto`
  supporting Microsoft Entra ID, Google Workspace, Okta, and Keycloak (ADR 0022).

  Implements Discovery (`/.well-known/openid-configuration`), PKCE (`S256`),
  `state` and `nonce` CSRF/replay checks, ID token signature verification against the
  provider's JWKS (`RS256`, `ES256`), ID token claim validation, domain allowlist
  enforcement, and automatic `User <-> Person` linking via `Accounts.ensure_person_for_user/2`.
  """

  require Logger

  alias Ravner.{Accounts, DeliverySettings, Repo}
  alias Ravner.Accounts.User

  @timeout_ms 8_000
  # Asymmetric algorithms only: "none" and HMAC (HS*) are rejected, since an HMAC key
  # would be the client secret and "none" carries no signature.
  @allowed_algs ["RS256", "ES256"]
  @allowed_default_roles %{
    "viewer" => :viewer,
    "editor" => :editor,
    "project_manager" => :project_manager,
    "product_owner" => :product_owner
  }

  @doc """
  Fetches the OIDC Discovery document (`/.well-known/openid-configuration`) for `issuer_url`.
  """
  @spec discover(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def discover(issuer_url, opts \\ []) when is_binary(issuer_url) do
    trimmed = String.trim(issuer_url) |> String.trim_trailing("/")

    if trimmed == "" do
      {:error, :missing_issuer_url}
    else
      url = "#{trimmed}/.well-known/openid-configuration"

      req =
        Req.new(url: url, receive_timeout: @timeout_ms, retry: false)
        |> Req.merge(Keyword.get(opts, :req_options, []))

      case Req.get(req) do
        {:ok, %Req.Response{status: 200, body: %{"authorization_endpoint" => _} = doc}} ->
          {:ok, doc}

        {:ok, %Req.Response{status: status}} ->
          {:error, {:discovery_http_error, status}}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  @doc """
  Builds the authorization redirect URL along with freshly generated PKCE verifier,
  `state`, and `nonce` values to persist in the user's signed session.
  """
  @spec build_authorization_request(String.t(), keyword()) ::
          {:ok,
           %{url: String.t(), state: String.t(), nonce: String.t(), code_verifier: String.t()}}
          | {:error, term()}
  def build_authorization_request(redirect_uri, opts \\ []) do
    status = DeliverySettings.oidc_status()

    if status.ready? do
      with {:ok, doc} <- discover(status.issuer_url, opts) do
        state = random_token(24)
        nonce = random_token(24)
        code_verifier = random_token(32)
        code_challenge = pkce_challenge(code_verifier)

        query =
          URI.encode_query(%{
            "response_type" => "code",
            "client_id" => status.client_id,
            "redirect_uri" => redirect_uri,
            "scope" => "openid email profile",
            "state" => state,
            "nonce" => nonce,
            "code_challenge" => code_challenge,
            "code_challenge_method" => "S256"
          })

        auth_endpoint = doc["authorization_endpoint"]
        sep = if String.contains?(auth_endpoint, "?"), do: "&", else: "?"

        {:ok,
         %{
           url: "#{auth_endpoint}#{sep}#{query}",
           state: state,
           nonce: nonce,
           code_verifier: code_verifier
         }}
      end
    else
      {:error, :oidc_not_configured}
    end
  end

  @doc """
  Exchanges an authorization `code` for tokens, validates ID token claims (`iss`, `aud`,
  `exp`, `nonce`), and returns the verified claims map.
  """
  @spec exchange_code(String.t(), String.t(), String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, term()}
  def exchange_code(code, redirect_uri, code_verifier, expected_nonce, opts \\ []) do
    status = DeliverySettings.oidc_status()
    client_secret = DeliverySettings.get("oidc_client_secret")

    with {:ok, doc} <- discover(status.issuer_url, opts),
         {:ok, token_body} <-
           post_token_exchange(
             doc["token_endpoint"],
             %{
               "grant_type" => "authorization_code",
               "code" => code,
               "redirect_uri" => redirect_uri,
               "client_id" => status.client_id,
               "client_secret" => client_secret,
               "code_verifier" => code_verifier
             },
             opts
           ) do
      decode_and_validate_id_token(
        token_body["id_token"],
        doc,
        status.client_id,
        expected_nonce,
        opts
      )
    end
  end

  @doc """
  Authenticates a user from verified OIDC claims: enforces email domain allowlist,
  blocks inactive users, optionally auto-provisions new users, and links/creates a
  `Person` profile via `Accounts.ensure_person_for_user/2`.
  """
  @spec authenticate_claims(map()) :: {:ok, User.t()} | {:error, term()}
  def authenticate_claims(claims) when is_map(claims) do
    status = DeliverySettings.oidc_status()
    raw_email = claims["email"] || claims["preferred_username"] || ""
    email = raw_email |> String.trim() |> String.downcase()
    name = claims["name"] || build_name(claims["given_name"], claims["family_name"])

    issuer = claims["iss"]
    subject = claims["sub"]

    cond do
      not (is_binary(subject) and subject != "") ->
        {:error, :missing_subject_claim}

      not (is_binary(issuer) and issuer != "") ->
        {:error, :missing_issuer_claim}

      claims["email_verified"] != true ->
        {:error, :email_not_verified}

      email == "" or not String.contains?(email, "@") ->
        {:error, :missing_email_claim}

      not email_domain_allowed?(email, status.allowed_domains) ->
        {:error, :domain_not_allowed}

      true ->
        find_or_provision_user({issuer, subject}, email, name, status)
    end
  end

  @doc """
  Verifies the ID token signature against the provider's JWKS (`jwks_uri` from the
  discovery document), then validates standard OIDC claims (`iss`, `aud`, `azp`, `exp`,
  `nonce`). Only `RS256` and `ES256` are accepted.

  `opts` accepts `:req_options`, merged into the JWKS request (used by tests).
  """
  @spec decode_and_validate_id_token(String.t() | nil, map(), String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, term()}
  def decode_and_validate_id_token(
        id_token,
        discovery_doc,
        expected_aud,
        expected_nonce,
        opts \\ []
      )

  def decode_and_validate_id_token(id_token, discovery_doc, expected_aud, expected_nonce, opts)
      when is_binary(id_token) do
    with [header_b64, payload_b64, sig_b64] <- String.split(id_token, "."),
         {:ok, header} <- decode_segment(header_b64),
         {:ok, claims} <- decode_segment(payload_b64),
         {:ok, signature} <- Base.url_decode64(sig_b64, padding: false),
         :ok <-
           verify_signature(
             header,
             "#{header_b64}.#{payload_b64}",
             signature,
             discovery_doc,
             opts
           ),
         :ok <- validate_claims(claims, discovery_doc["issuer"], expected_aud, expected_nonce) do
      {:ok, claims}
    else
      {:error, _} = err -> err
      _ -> {:error, :invalid_id_token}
    end
  end

  def decode_and_validate_id_token(_, _, _, _, _), do: {:error, :missing_id_token}

  # ── Private Helpers ─────────────────────────────────────────────────────────

  defp post_token_exchange(token_endpoint, form_params, opts) do
    req =
      Req.new(url: token_endpoint, form: form_params, receive_timeout: @timeout_ms, retry: false)
      |> Req.merge(Keyword.get(opts, :req_options, []))

    case Req.post(req) do
      {:ok, %Req.Response{status: 200, body: %{} = body}} ->
        {:ok, body}

      {:ok, %Req.Response{status: status, body: body}} ->
        Logger.warning("OIDC token exchange failed with status #{status}: #{inspect(body)}")
        {:error, {:token_exchange_failed, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp decode_segment(segment) do
    with {:ok, json} <- Base.url_decode64(segment, padding: false),
         {:ok, %{} = map} <- Jason.decode(json) do
      {:ok, map}
    else
      _ -> {:error, :invalid_id_token}
    end
  end

  # ponytail: the JWKS is fetched on every login, like discovery. Ceiling: one extra HTTP
  # round trip per sign-in and no protection against a slow JWKS endpoint beyond the timeout.
  # Upgrade path: cache keys per issuer with a TTL and refetch on unknown `kid`.
  defp verify_signature(%{"alg" => alg} = header, signing_input, signature, discovery_doc, opts)
       when alg in @allowed_algs do
    with {:ok, jwk} <- fetch_signing_key(discovery_doc["jwks_uri"], header, opts),
         true <- verify_with_jwk(alg, jwk, signing_input, signature) do
      :ok
    else
      false -> {:error, :invalid_signature}
      {:error, _} = err -> err
    end
  end

  defp verify_signature(_header, _input, _signature, _doc, _opts),
    do: {:error, :unsupported_alg}

  defp fetch_signing_key(jwks_uri, header, opts) when is_binary(jwks_uri) do
    req =
      Req.new(url: jwks_uri, receive_timeout: @timeout_ms, retry: false)
      |> Req.merge(Keyword.get(opts, :req_options, []))

    case Req.get(req) do
      {:ok, %Req.Response{status: 200, body: %{"keys" => keys}}} when is_list(keys) ->
        select_key(keys, header)

      {:ok, %Req.Response{status: status}} ->
        {:error, {:jwks_http_error, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp fetch_signing_key(_jwks_uri, _header, _opts), do: {:error, :missing_jwks_uri}

  defp select_key(keys, %{"alg" => alg} = header) do
    kty = if alg == "ES256", do: "EC", else: "RSA"

    candidates =
      Enum.filter(keys, fn key ->
        key["kty"] == kty and key["use"] in [nil, "sig"] and key["alg"] in [nil, alg]
      end)

    matching =
      case header["kid"] do
        nil -> candidates
        kid -> Enum.filter(candidates, &(&1["kid"] == kid))
      end

    case matching do
      [key] -> {:ok, key}
      [] -> {:error, :signing_key_not_found}
      _ -> {:error, :ambiguous_signing_key}
    end
  end

  defp verify_with_jwk("RS256", %{"n" => n, "e" => e}, input, signature) do
    with {:ok, n} <- Base.url_decode64(n, padding: false),
         {:ok, e} <- Base.url_decode64(e, padding: false) do
      :crypto.verify(:rsa, :sha256, input, signature, [e, n])
    else
      _ -> false
    end
  end

  defp verify_with_jwk("ES256", %{"crv" => "P-256", "x" => x, "y" => y}, input, signature)
       when byte_size(signature) == 64 do
    with {:ok, x} <- Base.url_decode64(x, padding: false),
         {:ok, y} <- Base.url_decode64(y, padding: false) do
      <<r::unsigned-big-integer-size(256), s::unsigned-big-integer-size(256)>> = signature
      # JWS carries ECDSA signatures as raw r || s; :crypto expects DER.
      der = :public_key.der_encode(:"ECDSA-Sig-Value", {:"ECDSA-Sig-Value", r, s})
      :crypto.verify(:ecdsa, :sha256, input, der, [<<4, x::binary, y::binary>>, :secp256r1])
    else
      _ -> false
    end
  end

  defp verify_with_jwk(_alg, _jwk, _input, _signature), do: false

  defp validate_claims(claims, expected_iss, expected_aud, expected_nonce) do
    now = System.system_time(:second)
    aud = claims["aud"]
    aud_match? = aud == expected_aud or (is_list(aud) and expected_aud in aud)

    cond do
      expected_iss && claims["iss"] != expected_iss ->
        {:error, :issuer_mismatch}

      not aud_match? ->
        {:error, :audience_mismatch}

      # OIDC Core 3.1.3.7: with several audiences, azp must be this client.
      is_list(aud) and length(aud) > 1 and claims["azp"] != expected_aud ->
        {:error, :authorized_party_mismatch}

      not is_integer(claims["exp"]) or claims["exp"] < now ->
        {:error, :token_expired}

      expected_nonce && claims["nonce"] != expected_nonce ->
        {:error, :nonce_mismatch}

      true ->
        :ok
    end
  end

  # Identity is (issuer, subject). A known identity always wins, whatever its email now
  # says. An email match links only an account that has no identity yet; an account
  # already bound to someone else is never taken over.
  defp find_or_provision_user({issuer, subject} = identity, email, name, status) do
    case Repo.get_by(User, oidc_issuer: issuer, oidc_subject: subject) do
      %User{} = user ->
        activate_user(user)

      nil ->
        bind_or_provision(identity, email, name, status)
    end
  end

  defp bind_or_provision({issuer, subject} = identity, email, name, status) do
    case Accounts.get_user_by_email(email) do
      %User{oidc_subject: nil} = user ->
        user
        |> Ecto.Changeset.change(oidc_issuer: issuer, oidc_subject: subject)
        |> Repo.update()
        |> case do
          {:ok, user} -> activate_user(user)
          {:error, reason} -> {:error, reason}
        end

      %User{} ->
        {:error, :identity_mismatch}

      nil ->
        cond do
          not status.auto_provision? ->
            {:error, :account_not_found}

          not allowlist_configured?(status.allowed_domains) ->
            {:error, :auto_provision_requires_allowlist}

          true ->
            provision_user(identity, email, name, status.default_role)
        end
    end
  end

  defp activate_user(%User{active: false}), do: {:error, :account_inactive}

  defp activate_user(%User{} = user) do
    ensure_person_best_effort(user)
    {:ok, user}
  end

  defp allowlist_configured?(csv) when is_binary(csv) do
    csv |> String.split(",", trim: true) |> Enum.any?(&(String.trim(&1) != ""))
  end

  defp allowlist_configured?(_), do: false

  defp provision_user({issuer, subject}, email, name, default_role_str) do
    role = Map.get(@allowed_default_roles, default_role_str, :viewer)
    random_password = random_token(32)

    changeset =
      %User{}
      |> User.admin_changeset(%{
        email: email,
        name: name || email,
        role: role,
        active: true
      })
      |> User.password_changeset(%{password: random_password})
      |> Ecto.Changeset.put_change(:confirmed_at, DateTime.utc_now(:second))
      |> Ecto.Changeset.change(oidc_issuer: issuer, oidc_subject: subject)

    case Repo.insert(changeset) do
      {:ok, user} ->
        ensure_person_best_effort(user)
        {:ok, user}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp ensure_person_best_effort(user) do
    _ = Accounts.ensure_person_for_user(user, actor: %{role: :admin})
    :ok
  end

  defp email_domain_allowed?(_email, ""), do: true
  defp email_domain_allowed?(_email, nil), do: true

  defp email_domain_allowed?(email, allowed_csv) do
    allowed =
      allowed_csv
      |> String.split(",", trim: true)
      |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
      |> Enum.reject(&(&1 == ""))

    if allowed == [] do
      true
    else
      domain = email |> String.split("@") |> List.last() |> to_string() |> String.downcase()
      domain in allowed
    end
  end

  defp build_name(first, last) do
    trimmed = String.trim("#{first} #{last}")
    if trimmed == "", do: nil, else: trimmed
  end

  defp pkce_challenge(verifier) do
    :crypto.hash(:sha256, verifier)
    |> Base.url_encode64(padding: false)
  end

  defp random_token(bytes) do
    :crypto.strong_rand_bytes(bytes)
    |> Base.url_encode64(padding: false)
  end
end
