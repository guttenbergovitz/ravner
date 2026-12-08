defmodule RavnerWeb.McpEnterpriseTokensTest do
  use RavnerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Ravner.Accounts
  alias Ravner.AccountsFixtures

  setup do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    original_token = Application.get_env(:ravner, :mcp_api_key)
    Application.delete_env(:ravner, :mcp_api_key)

    on_exit(fn ->
      if original_token do
        Application.put_env(:ravner, :mcp_api_key, original_token)
      else
        Application.delete_env(:ravner, :mcp_api_key)
      end
    end)

    %{admin: admin}
  end

  defp mcp_post(conn, token, payload) do
    conn
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer #{token}")
    |> post(~p"/mcp", Jason.encode!(payload))
  end

  describe "Enterprise ApiToken authentication on /mcp" do
    test "authenticates read-only viewer ApiToken scoped to /mcp and exposes Applications & RiskExceptions tools",
         %{conn: conn, admin: admin} do
      {:ok, _token, raw_secret} =
        Accounts.create_api_token(
          %{
            name: "Claude Read-Only",
            role: :viewer,
            allowed_ips: ["127.0.0.1/32"],
            allowed_paths: ["POST /mcp", "GET /mcp"],
            created_by_user_id: admin.id
          },
          actor: admin
        )

      conn =
        mcp_post(conn, raw_secret, %{
          "jsonrpc" => "2.0",
          "id" => 1,
          "method" => "tools/list"
        })

      assert conn.status == 200
      decoded = Jason.decode!(conn.resp_body)
      tool_names = Enum.map(decoded["result"]["tools"], & &1["name"])

      assert "list_applications" in tool_names
      assert "get_application" in tool_names
      assert "list_datastores" in tool_names
      assert "list_risk_exceptions" in tool_names
      assert "get_risk_exception" in tool_names
    end

    test "rejects ApiToken with 403 when remote IP is outside allowed_ips", %{
      conn: conn,
      admin: admin
    } do
      {:ok, _token, raw_secret} =
        Accounts.create_api_token(
          %{
            name: "VPN Only MCP",
            role: :viewer,
            allowed_ips: ["10.99.0.0/16"],
            allowed_paths: ["POST /mcp"],
            created_by_user_id: admin.id
          },
          actor: admin
        )

      conn =
        mcp_post(conn, raw_secret, %{
          "jsonrpc" => "2.0",
          "id" => 2,
          "method" => "tools/list"
        })

      assert conn.status == 403
      decoded = Jason.decode!(conn.resp_body)
      assert decoded["error"]["message"] =~ "not authorized"
    end

    test "rejects ApiToken with 403 when /mcp is not in allowed_paths", %{
      conn: conn,
      admin: admin
    } do
      {:ok, _token, raw_secret} =
        Accounts.create_api_token(
          %{
            name: "REST Only Token",
            role: :viewer,
            allowed_paths: ["GET /api/v1/*"],
            created_by_user_id: admin.id
          },
          actor: admin
        )

      conn =
        mcp_post(conn, raw_secret, %{
          "jsonrpc" => "2.0",
          "id" => 3,
          "method" => "tools/list"
        })

      assert conn.status == 403
      decoded = Jason.decode!(conn.resp_body)
      assert decoded["error"]["message"] =~ "not permitted"
    end

    test "rejects revoked ApiToken with 401", %{conn: conn, admin: admin} do
      {:ok, token, raw_secret} =
        Accounts.create_api_token(
          %{
            name: "Revoked Claude Token",
            role: :viewer,
            allowed_paths: ["POST /mcp"],
            created_by_user_id: admin.id
          },
          actor: admin
        )

      {:ok, _} = Accounts.revoke_api_token(token, actor: admin)

      conn =
        mcp_post(conn, raw_secret, %{
          "jsonrpc" => "2.0",
          "id" => 4,
          "method" => "tools/list"
        })

      assert conn.status == 401
      decoded = Jason.decode!(conn.resp_body)
      assert decoded["error"]["message"] =~ "revoked"
    end
  end

  describe "AdminLive.ApiTokens Claude/MCP preset" do
    test "prefills MCP read-only scope and renders Claude CLI snippet on creation", %{
      conn: conn,
      admin: admin
    } do
      conn = log_in_user(conn, admin)
      {:ok, view, _html} = live(conn, ~p"/admin/api-tokens")

      view |> element("button[phx-click='open_create_modal']") |> render_click()
      assert has_element?(view, "#btn-preset-claude-mcp")

      preset_html = view |> element("#btn-preset-claude-mcp") |> render_click()
      assert preset_html =~ "Claude MCP (Read-Only)"
      assert preset_html =~ "POST /mcp"

      view
      |> form("#api-token-form", %{
        token: %{
          name: "Claude Team Reader",
          role: "viewer",
          expiry_preset: "90",
          allowed_ips: "127.0.0.1/32",
          allowed_paths: "POST /mcp\nGET /mcp"
        }
      })
      |> render_submit()

      assert has_element?(view, "#api-token-secret-modal")
      assert has_element?(view, "#mcp-claude-cli-snippet")
      assert render(view) =~ "claude mcp add --transport http ravner"
      assert render(view) =~ "npx -y mcp-remote"
    end
  end
end
