defmodule Ravner.Scans.AliasAuditTest do
  use Ravner.DataCase, async: false

  alias Ravner.DomainsFixtures
  alias Ravner.Scans.{AliasAudit, SecurityRunner}
  alias Ravner.SecurityScans

  defmodule Dns do
    # Names that are not listed do not exist.
    def cname(name),
      do: Map.get(Application.get_env(:ravner, :alias_test_records), name, {:error, :nxdomain})
  end

  @keys [:alias_resolver, :alias_audit_req_opts, :scan_host_resolver, :alias_test_records] ++
          [:http_probe_req_opts, :curated_probes_req_opts]

  setup do
    previous = Map.new(@keys, &{&1, Application.fetch_env(:ravner, &1)})

    on_exit(fn ->
      Enum.each(previous, fn
        {key, {:ok, value}} -> Application.put_env(:ravner, key, value)
        {key, :error} -> Application.delete_env(:ravner, key)
      end)
    end)

    Application.put_env(:ravner, :alias_resolver, Dns)
    Application.put_env(:ravner, :scan_host_resolver, fn _ -> {:error, :nxdomain} end)
    answer(fn _ -> raise "no request expected" end)
  end

  defp answer(fun), do: Application.put_env(:ravner, :alias_audit_req_opts, plug: fun)

  defp page(status, body), do: answer(&Plug.Conn.send_resp(&1, status, body))

  defp records(map), do: Application.put_env(:ravner, :alias_test_records, map)

  defp audit(map, name \\ "shop.acme.test") do
    records(map)

    with {:ok, findings} <- AliasAudit.audit(name),
         do: Enum.map(findings, &{&1.severity, &1.title})
  end

  test "no alias, a missing domain and a working alias raise nothing" do
    assert audit(%{"shop.acme.test" => {:ok, nil}}) == []
    assert audit(%{}) == []

    assert audit(%{"shop.acme.test" => {:ok, "lb.host.com"}, "lb.host.com" => {:ok, nil}}) == []
  end

  test "a missing cloud address at the end of a chain can be taken over" do
    records(%{
      "shop.acme.test" => {:ok, "Shop.Partner.com."},
      "shop.partner.com" => {:ok, "acme-shop.azurewebsites.net"}
    })

    assert {:ok, [finding]} = AliasAudit.audit("shop.acme.test")
    assert finding.severity == "high"
    assert finding.title == "Alias of a cloud address that nobody uses"

    assert finding.detail["evidence"] ==
             "shop.acme.test → shop.partner.com → acme-shop.azurewebsites.net"
  end

  test "a target domain that nobody registered is serious, other missing names are not" do
    unregistered = %{"shop.acme.test" => {:ok, "www.gone.com"}, "com" => {:ok, nil}}

    assert audit(unregistered) == [{"high", "Alias of a domain that is not registered"}]

    assert audit(Map.put(unregistered, "gone.com", {:ok, nil})) ==
             [{"low", "Alias of a name that does not exist"}]

    # The registry did not answer, so it stays the smaller claim.
    assert audit(Map.put(unregistered, "gone.com", {:error, :servfail})) ==
             [{"low", "Alias of a name that does not exist"}]

    assert audit(%{"shop.acme.test" => {:ok, "app.corp.internal"}}) ==
             [{"low", "Alias of a name that does not exist"}]
  end

  test "a known service has to say that nobody uses the address" do
    dns = %{
      "shop.acme.test" => {:ok, "shop.s3-website.eu-central-1.amazonaws.com"},
      "shop.s3-website.eu-central-1.amazonaws.com" => {:ok, nil}
    }

    page(404, "<li>Message: The specified bucket does not exist</li>")
    assert audit(dns) == [{"high", "Alias of an unused Amazon S3 address"}]

    page(404, "<h1>Our own page not found</h1>")
    assert audit(dns) == []

    page(200, "Blog post: The specified bucket does not exist")
    assert audit(dns) == []

    answer(fn conn ->
      conn
      |> Plug.Conn.put_resp_header("location", "https://elsewhere.com/")
      |> Plug.Conn.send_resp(301, "")
    end)

    assert audit(dns) == []

    answer(&Req.Test.transport_error(&1, :timeout))
    assert {:error, "Amazon S3 did not answer"} = audit(dns)
  end

  test "a failed lookup and an endless chain are errors" do
    assert {:error, _} = audit(%{"shop.acme.test" => {:error, :timeout}})

    assert {:error, _} =
             audit(%{"shop.acme.test" => {:ok, "a.com"}, "a.com" => {:error, :servfail}})

    assert {:error, _} = audit(%{"shop.acme.test" => {:ok, "shop.acme.test"}})
  end

  test "a light scan keeps the finding when a later lookup fails and drops it when fixed" do
    down = [plug: &Req.Test.transport_error(&1, :econnrefused), retry: false]
    Application.put_env(:ravner, :http_probe_req_opts, down)
    Application.put_env(:ravner, :curated_probes_req_opts, down)

    domain = DomainsFixtures.domain_fixture(%{name: "alias-check.invalid"})

    seen = fn answer ->
      records(%{"alias-check.invalid" => answer})
      {:ok, scan} = SecurityRunner.run_security_scan_sync(domain.id, nil, :light)

      titles =
        for f <- SecurityScans.surface_findings_for_domain(domain.id),
            f.detail["source"] == "alias_audit",
            do: f.title

      {scan.coverage["phases"]["dns_alias"]["status"], titles}
    end

    title = "Alias of a cloud address that nobody uses"
    assert seen.({:ok, "gone.trafficmanager.net"}) == {"ok", [title]}
    assert seen.({:error, :timeout}) == {"error", [title]}
    assert seen.({:ok, nil}) == {"ok", []}
  end
end
