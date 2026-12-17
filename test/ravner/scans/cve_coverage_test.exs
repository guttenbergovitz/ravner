defmodule Ravner.Scans.CveCoverageTest do
  use Ravner.DataCase, async: false

  import Ravner.DomainsFixtures

  alias Ravner.Domains
  alias Ravner.Domains.DomainMetadata
  alias Ravner.Governance.RiskScore
  alias Ravner.Repo
  alias Ravner.Scans.{Coverage, CveCacheEntry, CveLookup}
  alias Ravner.SecurityScans.SecurityScan

  setup do
    original_opts = Application.get_env(:ravner, :cve_lookup_req_opts)
    original_enabled = Application.get_env(:ravner, :cve_lookup_enabled)
    Repo.delete_all(CveCacheEntry)

    if :ets.whereis(:cve_cache_table) != :undefined do
      :ets.delete_all_objects(:cve_cache_table)
    end

    on_exit(fn ->
      restore(:cve_lookup_req_opts, original_opts)
      restore(:cve_lookup_enabled, original_enabled)
    end)

    :ok
  end

  defp restore(key, nil), do: Application.delete_env(:ravner, key)
  defp restore(key, value), do: Application.put_env(:ravner, key, value)

  defp light(cve_status, unmeasured \\ []) do
    %{
      "mode" => "light",
      "phases" => %{
        "cve" => %{"status" => cve_status, "checked" => 1, "unmeasured" => unmeasured},
        "tls_headers" => %{"status" => "ok"}
      }
    }
  end

  defp osv_ok do
    plug = fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(200, Jason.encode!(%{"results" => [%{"vulns" => []}]}))
    end

    Application.put_env(:ravner, :cve_lookup_req_opts, plug: plug)
  end

  defp osv_500 do
    plug = fn conn -> Plug.Conn.send_resp(conn, 500, "boom") end
    Application.put_env(:ravner, :cve_lookup_req_opts, plug: plug)
  end

  describe "CveLookup.lookup_with_coverage/2" do
    test "no technologies detected is unverified, not a clean ok" do
      domain = domain_fixture()

      assert {:ok, [], phase} = CveLookup.lookup_with_coverage(domain.id, domain.name)
      assert phase["status"] == "unverified"
      assert phase["checked"] == 0
      assert phase["reason"] == "no technologies detected"
    end

    test "technology without a version is unverified and listed as unmeasured" do
      domain = domain_fixture()
      Domains.sync_tech_evidence(domain.id, [%{"name" => "jQuery"}])

      assert {:ok, [], phase} = CveLookup.lookup_with_coverage(domain.id, domain.name)
      assert phase["status"] == "unverified"
      assert [%{"name" => "jQuery", "reason" => "no usable version"}] = phase["unmeasured"]
    end

    test "technology with a version but no OSV ecosystem is unverified" do
      domain = domain_fixture()

      Domains.sync_tech_evidence(domain.id, [
        %{"name" => "CompletelyUnknownLibXYZ", "version" => "1.0.0"}
      ])

      assert {:ok, [], phase} = CveLookup.lookup_with_coverage(domain.id, domain.name)
      assert phase["status"] == "unverified"
      assert [%{"reason" => "no known OSV ecosystem"}] = phase["unmeasured"]
    end

    test "mixed evidence: checked ones are counted, the rest are named" do
      osv_ok()
      domain = domain_fixture()

      Domains.sync_tech_evidence(domain.id, [
        %{"name" => "jQuery", "version" => "3.6.0"},
        %{"name" => "CompletelyUnknownLibXYZ", "version" => "1.0.0"}
      ])

      assert {:ok, [], phase} = CveLookup.lookup_with_coverage(domain.id, domain.name)
      assert phase["status"] == "ok"
      assert phase["checked"] == 1
      assert Enum.any?(phase["unmeasured"], &(&1["name"] == "CompletelyUnknownLibXYZ"))
    end

    test "OSV failure is error, with the reason, and never clean" do
      osv_500()
      domain = domain_fixture()
      Domains.sync_tech_evidence(domain.id, [%{"name" => "jQuery", "version" => "3.6.0"}])

      assert {:error, _reason, phase} = CveLookup.lookup_with_coverage(domain.id, domain.name)
      assert phase["status"] == "error"
    end

    test "disabled by configuration is skipped" do
      Application.put_env(:ravner, :cve_lookup_enabled, false)
      domain = domain_fixture()

      assert {:ok, [], phase} = CveLookup.lookup_with_coverage(domain.id, domain.name)
      assert phase["status"] == "skipped"
    end

    test "lookup/2 keeps its old contract for other callers" do
      domain = domain_fixture()
      assert {:ok, []} = CveLookup.lookup(domain.id, domain.name)
    end
  end

  describe "Scans.Coverage" do
    test "nil coverage is legacy and never measures vulnerabilities" do
      assert Coverage.reliability(nil) == "legacy"
      refute Coverage.vulnerabilities_measured?(nil)
    end

    test "all phases ok is complete" do
      assert Coverage.reliability(light("ok")) == "complete"
      assert Coverage.vulnerabilities_measured?(light("ok"))
      assert Coverage.gaps(light("ok")) == []
    end

    test "unmeasured items make the scan partial but still measure the critical phase" do
      cov = light("ok", [%{"name" => "x", "reason" => "no usable version"}])

      assert Coverage.reliability(cov) == "partial"
      assert Coverage.vulnerabilities_measured?(cov)
      assert [gap] = Coverage.gaps(cov)
      assert gap =~ "cve"
    end

    test "unverified critical phase is unverified and does not measure vulnerabilities" do
      cov = light("unverified")

      assert Coverage.reliability(cov) == "unverified"
      refute Coverage.vulnerabilities_measured?(cov)
    end

    test "error in the critical phase is unverified" do
      assert Coverage.reliability(light("error")) == "unverified"
    end

    test "heavy measures vulnerabilities through the scanner phase" do
      cov = %{
        "mode" => "heavy",
        "phases" => %{"naabu" => %{"status" => "ok"}, "scanner" => %{"status" => "ok"}}
      }

      assert Coverage.reliability(cov) == "complete"
      assert Coverage.vulnerabilities_measured?(cov)
    end
  end

  describe "risk score uses coverage, not the timestamp alone" do
    defp completed_scan(domain, coverage) do
      Repo.insert!(%SecurityScan{
        domain_id: domain.id,
        tool: "light_scan",
        status: "completed",
        target: domain.name,
        completed_at: DateTime.utc_now() |> DateTime.truncate(:second),
        coverage: coverage,
        reliability: Coverage.reliability(coverage)
      })
    end

    defp cve_risk(domain) do
      # Both domains carry the scan timestamp, as production does after any scan.
      {:ok, _} =
        Domains.upsert_domain_metadata(domain.id, %{last_security_scan_at: DateTime.utc_now()})

      RiskScore.recalculate_for_domain(domain.id)
      Repo.get_by!(DomainMetadata, domain_id: domain.id)
    end

    test "a legacy scan (no coverage) does not count as a measured zero" do
      domain = domain_fixture()
      completed_scan(domain, nil)

      legacy = cve_risk(domain)

      fresh_domain = domain_fixture()
      completed_scan(fresh_domain, light("ok"))
      measured = cve_risk(fresh_domain)

      assert legacy.risk_coverage < measured.risk_coverage
    end

    test "a newer scan without coverage (breach lookup, standalone naabu) does not hide the measured CVE phase" do
      domain = domain_fixture()
      completed_scan(domain, light("ok"))

      Repo.insert!(%SecurityScan{
        domain_id: domain.id,
        tool: "breach_lookup",
        status: "completed",
        target: domain.name,
        completed_at: DateTime.utc_now() |> DateTime.truncate(:second),
        coverage: nil
      })

      with_breach = cve_risk(domain)

      unmeasured_domain = domain_fixture()
      completed_scan(unmeasured_domain, nil)
      without = cve_risk(unmeasured_domain)

      assert with_breach.risk_coverage > without.risk_coverage
    end
  end
end
