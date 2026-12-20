defmodule Ravner.Scans.TargetGuardTest do
  use Ravner.DataCase, async: false

  alias Ravner.DomainsFixtures
  alias Ravner.Scans.{Http, TargetGuard}

  setup do
    on_exit(fn ->
      Application.delete_env(:ravner, :scan_host_resolver)
      Application.delete_env(:ravner, :http_probe_req_opts)
    end)

    :ok
  end

  test "refuses private, loopback and metadata literals" do
    assert {:error, _} = TargetGuard.check("http://127.0.0.1:8080/")
    assert {:error, _} = TargetGuard.check("http://10.1.2.3/")
    assert {:error, _} = TargetGuard.check("http://169.254.169.254/latest/meta-data/")
    assert {:error, _} = TargetGuard.check("http://[::1]/")
  end

  test "refuses a hostname that resolves to a private address" do
    Application.put_env(:ravner, :scan_host_resolver, fn _ -> {:ok, [{10, 0, 0, 7}]} end)

    assert {:error, "target resolves to a private address"} =
             TargetGuard.check("https://victim.example/")
  end

  test "allows a public target and an unresolvable hostname" do
    Application.put_env(:ravner, :scan_host_resolver, fn
      "public.example" -> {:ok, [{93, 184, 216, 34}]}
      _ -> {:error, :nxdomain}
    end)

    assert :ok = TargetGuard.check("https://public.example/")
    assert :ok = TargetGuard.check("https://nothing-here.example/")
  end

  test "refuses unsupported schemes" do
    assert {:error, _} = TargetGuard.check("file:///etc/passwd")
    assert {:error, _} = TargetGuard.check("gopher://example.com/")
  end

  test "HTTP scan does not request a private redirect target" do
    test_pid = self()
    domain_name = "redirect-private-#{System.unique_integer([:positive])}.test"

    plug = fn conn ->
      send(test_pid, {:requested, conn.host})

      if conn.host == domain_name do
        conn
        |> Plug.Conn.put_resp_header("location", "http://127.0.0.1:9/internal")
        |> Plug.Conn.send_resp(302, "")
      else
        Plug.Conn.send_resp(conn, 404, "")
      end
    end

    Application.put_env(:ravner, :http_probe_req_opts, plug: plug)
    domain = DomainsFixtures.domain_fixture(%{name: domain_name})

    _ = Http.run_httpx_scan(domain.id)

    hosts = receive_all_hosts([])
    assert domain_name in hosts
    refute "127.0.0.1" in hosts
  end

  defp receive_all_hosts(acc) do
    receive do
      {:requested, host} -> receive_all_hosts([host | acc])
    after
      200 -> acc
    end
  end
end
