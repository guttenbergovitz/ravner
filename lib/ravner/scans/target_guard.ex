defmodule Ravner.Scans.TargetGuard do
  @moduledoc """
  Refuses scan targets that point at private, loopback, link-local or metadata
  addresses, both as literal IPs and as hostnames that resolve to them.

  Applied before each outbound request a scanner makes to a target. A hostname
  that does not resolve is allowed here: no connection can be made to it anyway.

  Known limit: a hostname is checked when the request is prepared, so a DNS
  answer that changes between the check and the connect (rebinding) is not
  covered. Redirect hops are checked by the scanner that follows them.
  """

  alias Ravner.Notifications.WebhookDispatcher

  @doc """
  Returns `:ok` for a public http(s) target, `{:error, reason}` otherwise.
  """
  @spec check(String.t()) :: :ok | {:error, String.t()}
  def check(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        cond do
          WebhookDispatcher.private_host?(host) ->
            {:error, "target is a private or loopback address"}

          resolves_private?(host) ->
            {:error, "target resolves to a private address"}

          true ->
            :ok
        end

      _ ->
        {:error, "unsupported target"}
    end
  end

  def check(_), do: {:error, "unsupported target"}

  defp resolves_private?(host) do
    resolver = Application.get_env(:ravner, :scan_host_resolver, &default_resolve/1)

    case resolver.(host) do
      {:ok, addrs} ->
        Enum.any?(addrs, &WebhookDispatcher.private_host?(to_string(:inet.ntoa(&1))))

      {:error, _} ->
        false
    end
  end

  defp default_resolve(host) do
    charlist = String.to_charlist(host)

    addrs =
      Enum.flat_map([:inet, :inet6], fn family ->
        case :inet.getaddrs(charlist, family) do
          {:ok, found} -> found
          {:error, _} -> []
        end
      end)

    if addrs == [], do: {:error, :nxdomain}, else: {:ok, addrs}
  end
end
