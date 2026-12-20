defmodule Ravner.Scans.CuratedProbesFailureTest do
  use ExUnit.Case, async: false

  alias Ravner.Scans.CuratedProbes

  setup do
    on_exit(fn -> Application.delete_env(:ravner, :curated_probes_req_opts) end)
    :ok
  end

  defp respond(status) do
    plug = fn conn -> Plug.Conn.send_resp(conn, status, "") end
    Application.put_env(:ravner, :curated_probes_req_opts, plug: plug)
  end

  defp five_probes, do: Enum.take(CuratedProbes.probes(), 5)

  test "server errors on every path are counted as failed, not clean" do
    respond(500)

    assert {:ok, [], %{probes: 5, failed: 5}} =
             CuratedProbes.probe("https://example.test", probes: five_probes())
  end

  test "rate limiting is a failed probe, not clean" do
    respond(429)

    assert {:ok, [], %{probes: 5, failed: 5}} =
             CuratedProbes.probe("https://example.test", probes: five_probes())
  end

  test "not found on every path is a clean result, not a failure" do
    respond(404)

    assert {:ok, [], %{probes: 5, failed: 0}} =
             CuratedProbes.probe("https://example.test", probes: five_probes())
  end

  # Regression: the probe request must reach the server. An invalid request option used to
  # raise on every path and was reported as clean, so exposures were never detected.
  test "an exposed .env file is detected through the real request path" do
    env_probe = Enum.find(CuratedProbes.probes(), &(&1.path == "/.env"))
    body = "APP_KEY=base64:abcd\nDB_PASSWORD=secret123\n"

    plug = fn conn -> Plug.Conn.send_resp(conn, 200, body) end
    Application.put_env(:ravner, :curated_probes_req_opts, plug: plug)

    assert {:ok, [finding], %{probes: 1, failed: 0}} =
             CuratedProbes.probe("https://example.test", probes: [env_probe])

    assert finding.severity in ["critical", "high"]
  end
end
