defmodule Ravner.Scans.LightPhaseFailureTest do
  use Ravner.DataCase, async: false

  import Ecto.Query

  alias Ravner.Domains.Domain
  alias Ravner.DomainsFixtures
  alias Ravner.Repo
  alias Ravner.Scans.SecurityRunner
  alias Ravner.SecurityScans.SecurityScan

  @keys [:scan_host_resolver, :http_probe_req_opts, :curated_probes_req_opts]

  setup do
    previous = Map.new(@keys, &{&1, Application.fetch_env(:ravner, &1)})

    on_exit(fn ->
      Enum.each(previous, fn
        {key, {:ok, value}} -> Application.put_env(:ravner, key, value)
        {key, :error} -> Application.delete_env(:ravner, key)
      end)
    end)

    down = [adapter: fn request -> {request, %Req.TransportError{reason: :timeout}} end]
    Application.put_env(:ravner, :scan_host_resolver, fn _ -> {:error, :nxdomain} end)
    Application.put_env(:ravner, :http_probe_req_opts, down)
    Application.put_env(:ravner, :curated_probes_req_opts, down)

    domain = DomainsFixtures.domain_fixture()

    Repo.update_all(from(d in Domain, where: d.id == ^domain.id),
      set: [name: "phase-failure.invalid"]
    )

    {:ok, domain: domain}
  end

  test "an unreachable target is recorded phase by phase, never as clean", %{domain: domain} do
    SecurityRunner.run_security_scan_sync(domain.id, nil, :light)

    scan = Repo.one!(from s in SecurityScan, where: s.domain_id == ^domain.id)
    phases = scan.coverage["phases"]

    assert scan.status == "completed"
    assert phases["http_probe"]["status"] == "error"
    assert phases["curated_probes"]["status"] == "error"
    assert phases["tls_headers"]["status"] == "error"
    assert scan.summary =~ "HTTP probe error"
    assert scan.summary =~ "exposure probes error"
  end
end
