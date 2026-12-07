defmodule RavnerWeb.AdminLive.SsoSettings do
  @moduledoc """
  Admin LiveView for configuring Enterprise OIDC Single Sign-On (Entra ID,
  Google Workspace, Okta, Keycloak) with live Discovery verification (ADR 0022).
  """
  use RavnerWeb, :live_view

  alias Ravner.Accounts.OidcClient
  alias Ravner.DeliverySettings

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Single Sign-On (OIDC)")
     |> assign(:oidc, DeliverySettings.oidc_status())
     |> assign(:discovery_result, nil)
     |> assign(:redirect_uri, url(~p"/auth/oidc/callback"))}
  end

  @impl true
  def handle_event("save_oidc", %{"oidc" => params}, socket) do
    {:ok, :saved} = DeliverySettings.save_oidc_settings(params)

    {:noreply,
     socket
     |> assign(:oidc, DeliverySettings.oidc_status())
     |> assign(:discovery_result, nil)
     |> put_flash(:info, "OIDC SSO settings saved.")}
  end

  @impl true
  def handle_event("test_discovery", _params, socket) do
    issuer = socket.assigns.oidc.issuer_url

    result =
      case OidcClient.discover(issuer) do
        {:ok, doc} ->
          {:ok, "Discovery succeeded — authorization_endpoint: #{doc["authorization_endpoint"]}"}

        {:error, reason} ->
          {:error, "Discovery failed: #{inspect(reason)}"}
      end

    {:noreply, assign(socket, :discovery_result, result)}
  end

  @impl true
  def handle_event("clear_secret", _params, socket) do
    {:ok, :cleared} = DeliverySettings.clear_oidc_secret()

    {:noreply,
     socket
     |> assign(:oidc, DeliverySettings.oidc_status())
     |> assign(:discovery_result, nil)
     |> put_flash(:info, "OIDC client secret cleared and SSO disabled.")}
  end
end
