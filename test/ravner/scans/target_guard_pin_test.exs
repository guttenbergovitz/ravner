defmodule Ravner.Scans.TargetGuardPinTest do
  # Not async: the DNS answer is swapped through application env.
  use ExUnit.Case, async: false

  alias Ravner.Scans.SameSiteRequest
  alias Ravner.Scans.TargetGuard

  setup do
    on_exit(fn -> Application.delete_env(:ravner, :scan_host_resolver) end)
    :ok
  end

  defp resolver(answer), do: Application.put_env(:ravner, :scan_host_resolver, fn _ -> answer end)

  test "a public name is pinned to its address, keeping the original host and TLS name" do
    resolver({:ok, [{93, 184, 216, 34}]})

    assert {:ok, "https://93.184.216.34/login", opts} =
             TargetGuard.pin("https://pinned.test/login")

    assert {"host", "pinned.test"} in Keyword.fetch!(opts, :headers)
    assert Keyword.fetch!(opts, :connect_options) == [hostname: "pinned.test"]
  end

  test "a name that resolves to a private address is refused" do
    resolver({:ok, [{10, 0, 0, 5}]})

    assert {:error, "target resolves to a private address"} =
             TargetGuard.pin("https://internal.test/")
  end

  # Rebinding: the first answer is public, a second answer would be private. The request must
  # connect to the address checked the first time, so the name is resolved exactly once.
  test "the name is resolved once, so a changed answer cannot redirect the connection" do
    test_pid = self()

    Application.put_env(:ravner, :scan_host_resolver, fn _host ->
      send(test_pid, :resolved)
      {:ok, [{93, 184, 216, 34}]}
    end)

    plug = fn conn ->
      assert Plug.Conn.get_req_header(conn, "host") == ["rebind.test"]
      Plug.Conn.send_resp(conn, 200, "ok")
    end

    assert {:ok, %Req.Response{status: 200}, "https://rebind.test/"} =
             SameSiteRequest.request(:get, "https://rebind.test/", plug: plug)

    assert_received :resolved
    refute_received :resolved
  end
end
