defmodule Ravner.Scans.HttpRedirectTest do
  use Ravner.DataCase, async: false

  alias Ravner.DomainsFixtures
  alias Ravner.Scans.Http

  # Domain A redirects to an unrelated domain B that serves headers and a tech stack.
  # Nothing about B may be attributed to A.
  setup do
    a = "redirect-a-#{System.unique_integer([:positive])}.test"
    b = "redirect-b-#{System.unique_integer([:positive])}.example"

    plug = fn conn ->
      cond do
        conn.host == a ->
          conn
          |> Plug.Conn.put_resp_header("location", "https://#{b}/landing")
          |> Plug.Conn.send_resp(302, "")

        conn.host == b ->
          conn
          |> Plug.Conn.put_resp_content_type("text/html")
          |> Plug.Conn.put_resp_header("server", "nginx/1.25")
          |> Plug.Conn.put_resp_header("strict-transport-security", "max-age=31536000")
          |> Plug.Conn.send_resp(200, "<html><body>hi</body></html>")

        true ->
          Plug.Conn.send_resp(conn, 404, "")
      end
    end

    Application.put_env(:ravner, :http_probe_req_opts, plug: plug)
    on_exit(fn -> Application.delete_env(:ravner, :http_probe_req_opts) end)

    domain = DomainsFixtures.domain_fixture(%{name: a})
    %{domain: domain, a: a, b: b}
  end

  test "external redirect: target domain's headers and tech are not returned for the scanned domain",
       %{domain: domain} do
    assert {:ok, data} = Http.run_httpx_scan(domain.id)

    assert data.security_headers in [nil, %{}]
    assert data.server_header in [nil, ""]
    assert data.tech_stack in [nil, []]
    assert data.hosting_platform in [nil, ""]
  end

  test "scan target stays on the scanned domain when the redirect leaves it", %{a: a, b: b} do
    assert Http.scan_target_url(a, "https://#{b}/landing") == "https://#{a}"
    assert Http.scan_target_url(a, nil) == "https://#{a}"
  end

  test "scan target follows an internal redirect within the same domain", %{a: a} do
    assert Http.scan_target_url(a, "https://#{a}/login") == "https://#{a}/login"
  end
end
