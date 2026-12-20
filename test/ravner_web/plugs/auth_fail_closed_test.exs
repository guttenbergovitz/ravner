defmodule RavnerWeb.Plugs.AuthFailClosedTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest, only: [build_conn: 2]

  alias RavnerWeb.Plugs.RequireApiAuth
  alias RavnerWeb.Plugs.RequireMcpAuth
  alias RavnerWeb.Plugs.RequireMetricsAuth

  setup do
    keys = [
      :environment,
      :allow_unauthenticated_dev,
      :api_key,
      :mcp_api_key,
      :metrics_bearer_token
    ]

    saved = Map.new(keys, &{&1, Application.get_env(:ravner, &1)})

    # No tokens configured, the situation a freshly started dev or test server is in.
    Application.delete_env(:ravner, :api_key)
    Application.delete_env(:ravner, :mcp_api_key)
    Application.delete_env(:ravner, :metrics_bearer_token)
    System.delete_env("RAVNER_API_KEY")
    System.delete_env("RAVNER_MCP_API_KEY")
    System.delete_env("METRICS_BEARER_TOKEN")
    Application.put_env(:ravner, :allow_unauthenticated_dev, false)

    on_exit(fn ->
      Enum.each(saved, fn
        {k, nil} -> Application.delete_env(:ravner, k)
        {k, v} -> Application.put_env(:ravner, k, v)
      end)
    end)

    :ok
  end

  defp request, do: build_conn(:get, "/anything") |> Plug.Conn.fetch_query_params()

  describe "without a token and without the dev flag" do
    test "API refuses a request in every environment" do
      for env <- [:dev, :test, :prod] do
        Application.put_env(:ravner, :environment, env)
        conn = RequireApiAuth.call(request(), [])
        assert conn.status == 401, "expected 401 in #{env}"
        assert conn.halted
      end
    end

    test "MCP refuses a request in every environment" do
      for env <- [:dev, :test, :prod] do
        Application.put_env(:ravner, :environment, env)
        conn = RequireMcpAuth.call(request(), [])
        assert conn.status == 401, "expected 401 in #{env}"
        assert conn.halted
      end
    end

    test "metrics refuses a request in every environment" do
      for env <- [:dev, :test, :prod] do
        Application.put_env(:ravner, :environment, env)
        conn = RequireMetricsAuth.call(request(), [])
        assert conn.status == 401, "expected 401 in #{env}"
        assert conn.halted
      end
    end
  end

  describe "with the explicit dev flag" do
    test "dev flag opens the surfaces outside production" do
      Application.put_env(:ravner, :environment, :dev)
      Application.put_env(:ravner, :allow_unauthenticated_dev, true)

      refute RequireMetricsAuth.call(request(), []).halted
      refute RequireApiAuth.call(request(), []).halted
      refute RequireMcpAuth.call(request(), []).halted
    end

    test "dev flag is ignored in production" do
      Application.put_env(:ravner, :environment, :prod)
      Application.put_env(:ravner, :allow_unauthenticated_dev, true)

      assert RequireMetricsAuth.call(request(), []).status == 401
      assert RequireApiAuth.call(request(), []).status == 401
      assert RequireMcpAuth.call(request(), []).status == 401
    end
  end
end
