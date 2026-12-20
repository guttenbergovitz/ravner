defmodule RavnerWeb.OidcAuthController do
  @moduledoc """
  Handles Enterprise OIDC Single Sign-On login initiation and callback (ADR 0022).
  """
  use RavnerWeb, :controller

  alias Ravner.Accounts.OidcClient
  alias RavnerWeb.UserAuth

  def login(conn, _params) do
    redirect_uri = url(~p"/auth/oidc/callback")

    case OidcClient.build_authorization_request(redirect_uri) do
      {:ok, %{url: auth_url, state: state, nonce: nonce, code_verifier: verifier}} ->
        conn
        |> put_session(:oidc_state, state)
        |> put_session(:oidc_nonce, nonce)
        |> put_session(:oidc_verifier, verifier)
        |> redirect(external: auth_url)

      {:error, _reason} ->
        conn
        |> put_flash(:error, "Single Sign-On is not configured or unavailable.")
        |> redirect(to: ~p"/users/log-in")
    end
  end

  def callback(conn, %{"code" => code, "state" => state}) do
    expected_state = get_session(conn, :oidc_state)
    expected_nonce = get_session(conn, :oidc_nonce)
    code_verifier = get_session(conn, :oidc_verifier)
    redirect_uri = url(~p"/auth/oidc/callback")

    conn =
      conn
      |> delete_session(:oidc_state)
      |> delete_session(:oidc_nonce)
      |> delete_session(:oidc_verifier)

    if is_binary(expected_state) and Plug.Crypto.secure_compare(expected_state, state) do
      with {:ok, claims} <-
             OidcClient.exchange_code(code, redirect_uri, code_verifier, expected_nonce),
           {:ok, user} <- OidcClient.authenticate_claims(claims) do
        UserAuth.log_in_user(conn, user)
      else
        {:error, :account_inactive} ->
          fail_login(conn, "Your account is inactive. Contact an administrator.")

        {:error, :domain_not_allowed} ->
          fail_login(conn, "Your email domain is not authorized for SSO login.")

        {:error, :account_not_found} ->
          fail_login(conn, "No Ravner account exists for your email. Request an invite.")

        {:error, :email_not_verified} ->
          fail_login(conn, "Your identity provider has not verified your email address.")

        {:error, :identity_mismatch} ->
          fail_login(conn, "This account is linked to a different SSO identity.")

        {:error, _reason} ->
          fail_login(conn, "SSO authentication failed. Please try again.")
      end
    else
      fail_login(conn, "Invalid SSO state parameter. Please try again.")
    end
  end

  def callback(conn, _params) do
    fail_login(conn, "SSO login was cancelled or returned an error.")
  end

  defp fail_login(conn, message) do
    conn
    |> put_flash(:error, message)
    |> redirect(to: ~p"/users/log-in")
  end
end
