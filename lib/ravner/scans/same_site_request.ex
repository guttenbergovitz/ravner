defmodule Ravner.Scans.SameSiteRequest do
  @moduledoc """
  HTTP request that follows redirects only within the scanned site.

  Req's own redirect following checks nothing: a redirect to another domain would
  fetch that domain's pages and headers and record them against the scanned domain.
  Here redirects are followed by hand. Each hop is checked against the scanned host
  (`Ravner.Scans.external_redirect?/2`) and against the target guard. A redirect that
  leaves the site stops the request with `{:error, {:external_redirect, host}}`.
  """

  alias Ravner.Scans
  alias Ravner.Scans.TargetGuard

  @max_hops 5
  @redirect_statuses [301, 302, 303, 307, 308]

  @doc """
  Sends `method` (`:get` or `:head`) to `url` and returns `{:ok, response, final_url}`.

  `req_opts` are passed to `Req.request/1`. Redirects are never followed by Req itself.
  """
  @spec request(atom(), String.t(), keyword()) ::
          {:ok, Req.Response.t(), String.t()} | {:error, term()}
  def request(method, url, req_opts \\ []) when is_binary(url) do
    origin_host = URI.parse(url).host
    do_request(method, url, origin_host, req_opts, @max_hops)
  end

  defp do_request(method, url, origin_host, req_opts, hops) do
    case TargetGuard.pin(url) do
      {:ok, pinned_url, pin_opts} ->
        opts =
          [method: method, url: pinned_url, redirect: false, retry: false]
          |> Keyword.merge(req_opts)
          |> then(&TargetGuard.merge_pin_opts(&1, pin_opts))

        handle_response(Req.request(opts), method, url, origin_host, req_opts, hops)

      {:error, reason} ->
        {:error, {:blocked, reason}}
    end
  end

  defp handle_response(result, method, url, origin_host, req_opts, hops) do
    case result do
      {:ok, %Req.Response{status: status} = response} when status in @redirect_statuses ->
        case location(response) do
          nil -> {:ok, response, url}
          location -> follow(method, url, location, origin_host, req_opts, hops)
        end

      {:ok, %Req.Response{} = response} ->
        {:ok, response, url}

      {:error, _reason} = error ->
        error
    end
  end

  defp follow(_method, _url, _location, _origin_host, _req_opts, 0),
    do: {:error, :too_many_redirects}

  defp follow(method, url, location, origin_host, req_opts, hops) do
    next = url |> URI.merge(location) |> URI.to_string()

    if Scans.external_redirect?(origin_host, next) do
      {:error, {:external_redirect, URI.parse(next).host}}
    else
      do_request(method, next, origin_host, req_opts, hops - 1)
    end
  end

  defp location(%Req.Response{headers: headers}) do
    case Map.get(headers, "location") do
      [value | _] -> value
      value when is_binary(value) -> value
      _ -> nil
    end
  end
end
