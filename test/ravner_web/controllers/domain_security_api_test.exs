defmodule RavnerWeb.DomainSecurityApiTest do
  use RavnerWeb.ConnCase, async: false

  import Ravner.AccountsFixtures
  import Ravner.DomainsFixtures

  alias Ravner.Accounts
  alias Ravner.SecurityScans

  setup do
    domain = domain_fixture()

    {:ok, scan} =
      SecurityScans.create_scan(%{domain_id: domain.id, tool: "light_scan", status: "completed"})

    {:ok, _} =
      SecurityScans.create_finding(%{
        security_scan_id: scan.id,
        severity: "high",
        title: "Exposed .env file",
        target: "https://#{domain.name}/.env",
        detail: %{"source" => "curated_probes", "evidence" => "DB_PASSWORD=hunter2"}
      })

    %{domain: domain}
  end

  defp api(conn, user) do
    token = Accounts.generate_user_session_token(user)

    conn
    |> put_req_header("authorization", "Bearer " <> token)
    |> put_req_header("accept", "application/vnd.api+json")
  end

  defp mcp(conn, user, domain_id) do
    conn
    |> api(user)
    |> put_req_header("accept", "application/json")
    |> put_req_header("content-type", "application/json")
    |> post(
      ~p"/mcp",
      Jason.encode!(%{
        jsonrpc: "2.0",
        id: 1,
        method: "tools/call",
        params: %{name: "get_domain_security", arguments: %{input: %{id: domain_id}}}
      })
    )
  end

  test "REST returns findings without probe evidence", %{conn: conn, domain: domain} do
    user = user_fixture(%{role: :viewer})
    conn = conn |> api(user) |> get("/api/v1/domains/#{domain.id}/security")

    body = response(conn, 200)
    refute body =~ "hunter2"

    report = Jason.decode!(body)
    assert report["severity_counts"]["high"] == 1
    assert [%{"title" => "Exposed .env file"}] = report["findings"]
    assert report["last_scan"]
    assert Map.has_key?(report["risk"], "grade")
  end

  test "MCP tool returns the same report", %{conn: conn, domain: domain} do
    body = conn |> mcp(user_fixture(%{role: :viewer}), domain.id) |> response(200)

    assert body =~ "Exposed .env file"
    refute body =~ "hunter2"
  end

  test "a scoped user gets nothing for a domain outside their scope", %{
    conn: conn,
    domain: domain
  } do
    user = user_fixture(%{role: :project_manager})

    rest = conn |> api(user) |> get("/api/v1/domains/#{domain.id}/security")
    assert rest.status in [403, 404]
    refute rest.resp_body =~ "Exposed .env file"

    refute build_conn() |> mcp(user, domain.id) |> response(200) =~ "Exposed .env file"
  end

  test "the route is in the OpenAPI document", %{conn: conn} do
    conn = conn |> log_in_user(user_fixture(%{role: :admin})) |> get("/api/v1/open_api")

    assert %{"paths" => paths} = Jason.decode!(response(conn, 200))
    assert Enum.any?(Map.keys(paths), &String.ends_with?(&1, "/domains/{id}/security"))
  end
end
