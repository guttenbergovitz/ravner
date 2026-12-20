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

  @doc """
  Resolves the target once and returns the request pinned to a validated public address.

  Returns `{:ok, request_url, extra_req_opts}`. `request_url` carries the address, and
  `extra_req_opts` keep the original Host header and TLS server name, so the certificate
  and virtual host still match. The connection goes to the address checked here, so a
  DNS answer that changes later (rebinding) cannot send it elsewhere.

  An unresolvable name is returned unchanged: no connection can be made to it.
  """
  @spec pin(String.t()) :: {:ok, String.t(), keyword()} | {:error, String.t()}
  def pin(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host} = uri
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        cond do
          WebhookDispatcher.private_host?(host) ->
            {:error, "target is a private or loopback address"}

          literal_ip?(host) ->
            {:ok, url, []}

          true ->
            pin_resolved(url, uri, host)
        end

      _ ->
        {:error, "unsupported target"}
    end
  end

  def pin(_), do: {:error, "unsupported target"}

  @doc "Adds the options a pinned request needs to an existing request option list."
  @spec merge_pin_opts(keyword(), keyword()) :: keyword()
  def merge_pin_opts(req_opts, []), do: req_opts

  def merge_pin_opts(req_opts, extra) do
    headers = Keyword.get(req_opts, :headers, []) ++ Keyword.get(extra, :headers, [])

    connect =
      Keyword.merge(
        Keyword.get(req_opts, :connect_options, []),
        Keyword.get(extra, :connect_options, [])
      )

    req_opts
    |> Keyword.put(:headers, headers)
    |> Keyword.put(:connect_options, connect)
  end

  defp pin_resolved(url, uri, host) do
    case resolve_all(host) do
      {:ok, [_ | _] = addrs} ->
        if Enum.any?(addrs, &WebhookDispatcher.private_host?(to_string(:inet.ntoa(&1)))) do
          {:error, "target resolves to a private address"}
        else
          [addr | _] = addrs
          ip = addr |> :inet.ntoa() |> to_string()
          ip_host = if tuple_size(addr) == 8, do: "[#{ip}]", else: ip
          pinned = %{uri | host: ip_host} |> URI.to_string()

          {:ok, pinned,
           [headers: [{"host", host_header(uri)}], connect_options: [hostname: host]]}
        end

      _ ->
        {:ok, url, []}
    end
  end

  defp host_header(%URI{host: host, port: port, scheme: scheme}) do
    if port in [nil, default_port(scheme)], do: host, else: "#{host}:#{port}"
  end

  defp default_port("https"), do: 443
  defp default_port(_), do: 80

  defp literal_ip?(host) do
    case :inet.parse_address(String.to_charlist(host)) do
      {:ok, _} -> true
      _ -> false
    end
  end

  defp resolve_all(host) do
    resolver = Application.get_env(:ravner, :scan_host_resolver, &default_resolve/1)

    case resolver.(host) do
      {:ok, addrs} -> {:ok, addrs}
      {:error, reason} -> {:error, reason}
    end
  end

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
