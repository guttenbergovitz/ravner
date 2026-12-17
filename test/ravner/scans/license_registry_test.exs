defmodule Ravner.Scans.LicenseRegistryTest do
  use Ravner.DataCase, async: false

  alias Ravner.Scans.{LicenseRegistry, LicenseRegistryEntry}
  alias Ravner.Repo

  # Serves npm-style responses from a map keyed by the request path. Sends each
  # request to the test process, so the cache can be checked by counting hits.
  defp stub(responses) do
    test_pid = self()

    plug = fn conn ->
      send(test_pid, {:npm_request, conn.request_path})

      case Map.get(responses, conn.request_path) do
        nil ->
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.send_resp(404, ~s({"error":"not found"}))

        body ->
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.send_resp(200, Jason.encode!(body))
      end
    end

    Application.put_env(:ravner, :npm_license_req_opts, plug: plug, retry: false)
    on_exit(fn -> Application.delete_env(:ravner, :npm_license_req_opts) end)
  end

  test "is off in the test environment, so no request leaves the process" do
    refute LicenseRegistry.enabled?()
  end

  test "returns the licence string the registry reports" do
    stub(%{"/left-pad/1.3.0" => %{"license" => "MIT"}})

    assert LicenseRegistry.fill("left-pad", "1.3.0") == {:ok, "MIT"}
  end

  test "reads the licence object form and joins list forms" do
    stub(%{
      "/old-pkg/1.0.0" => %{"license" => %{"type" => "BSD-2-Clause"}},
      "/dual/2.0.0" => %{"license" => [%{"type" => "MIT"}, "Apache-2.0"]}
    })

    assert LicenseRegistry.fill("old-pkg", "1.0.0") == {:ok, "BSD-2-Clause"}
    assert LicenseRegistry.fill("dual", "2.0.0") == {:ok, "MIT OR Apache-2.0"}
  end

  test "a missing package is an error, not a nil licence" do
    stub(%{})

    assert {:error, reason} = LicenseRegistry.fill("ghost", "0.0.1")
    assert reason =~ "not found"
  end

  test "scoped names are encoded in the request path" do
    stub(%{"/@scope%2Fpkg/1.0.0" => %{"license" => "ISC"}})

    assert LicenseRegistry.fill("@scope/pkg", "1.0.0") == {:ok, "ISC"}
    assert_received {:npm_request, "/@scope%2Fpkg/1.0.0"}
  end

  test "a second lookup is served from the cache, not the network" do
    stub(%{"/left-pad/1.3.0" => %{"license" => "MIT"}})

    assert {:ok, "MIT"} = LicenseRegistry.fill("left-pad", "1.3.0")
    assert {:ok, "MIT"} = LicenseRegistry.fill("left-pad", "1.3.0")

    assert_received {:npm_request, _}
    refute_received {:npm_request, _}
  end

  test "a failed lookup is not cached, so the next run asks again" do
    stub(%{})

    assert {:error, _} = LicenseRegistry.fill("ghost", "0.0.1")
    assert Repo.get_by(LicenseRegistryEntry, package: "ghost") == nil
  end
end
