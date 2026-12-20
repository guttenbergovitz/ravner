defmodule Ravner.Scans.RepoScannerTest do
  use Ravner.DataCase, async: false

  alias Ravner.DomainsFixtures
  alias Ravner.Integrations.VCS
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.Scans.CveCacheEntry
  alias Ravner.Scans.RepoScanner
  alias Ravner.SecurityScans
  alias Ravner.SecurityScans.SecurityScan

  setup do
    original_cve_opts = Application.get_env(:ravner, :cve_lookup_req_opts)
    original_bb_opts = Application.get_env(:ravner, :bitbucket_req_opts)
    original_repo_lookup = Application.get_env(:ravner, :repo_scan_lookup)

    Repo.delete_all(CveCacheEntry)

    if :ets.whereis(:cve_cache_table) != :undefined do
      :ets.delete_all_objects(:cve_cache_table)
    end

    on_exit(fn ->
      restore_env(:cve_lookup_req_opts, original_cve_opts)
      restore_env(:bitbucket_req_opts, original_bb_opts)
      restore_env(:repo_scan_lookup, original_repo_lookup)
    end)

    # Set up test admin user for Ash actions
    admin = Ravner.AccountsFixtures.user_fixture()
    {:ok, admin} = admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Repo.update()

    # Create VCS integration
    {:ok, _integration} =
      VCS.create_integration(%{
        name: "Test Bitbucket",
        provider: "bitbucket",
        workspace: "testorg",
        token: "secret_token_123",
        active: true
      })

    domain =
      DomainsFixtures.domain_fixture(%{
        name: "scan-test-#{System.unique_integer([:positive])}.com"
      })

    {:ok, admin: admin, domain: domain}
  end

  defp restore_env(key, nil), do: Application.delete_env(:ravner, key)
  defp restore_env(key, value), do: Application.put_env(:ravner, key, value)

  defp stub_bitbucket_files(files_map) do
    plug = fn conn ->
      path = conn.request_path
      # Matches: /2.0/repositories/:workspace/:slug/src/:branch/:filename
      matched_file =
        Enum.find(files_map, fn {filename, _content} ->
          String.ends_with?(path, "/#{filename}")
        end)

      case matched_file do
        {_filename, content} ->
          conn
          |> Plug.Conn.put_resp_content_type("text/plain")
          |> Plug.Conn.send_resp(200, content)

        nil ->
          # Repository root is reachable; a 404 below it means the file is absent.
          if String.contains?(path, "/src/") do
            conn
            |> Plug.Conn.put_resp_content_type("application/json")
            |> Plug.Conn.send_resp(
              404,
              Jason.encode!(%{"type" => "error", "error" => %{"message" => "Not found"}})
            )
          else
            conn
            |> Plug.Conn.put_resp_content_type("application/json")
            |> Plug.Conn.send_resp(200, Jason.encode!(%{"slug" => "stable-app"}))
          end
      end
    end

    Application.put_env(:ravner, :bitbucket_req_opts, plug: plug)
  end

  # Stubs OSV for the repository scan (Vulns.Lookup) and for the domain CVE lookup. Only
  # OSV is enabled in tests: NVD, GHSA and KEV/EPSS would otherwise reach the network.
  defp stub_osv_responses(vuln_map) do
    results_for = fn queries ->
      Enum.map(queries || [], fn q ->
        pkg = get_in(q, ["package", "name"])
        ver = q["version"]
        %{"vulns" => Map.get(vuln_map, {pkg, ver}, [])}
      end)
    end

    plug = fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      decoded = Jason.decode!(body)

      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(200, Jason.encode!(%{"results" => results_for.(decoded["queries"])}))
    end

    # Osv.fetch/2 calls post with %{queries: [...]} and expects the decoded body back.
    post = fn body -> {:ok, %{"results" => results_for.(body.queries)}} end

    Application.put_env(:ravner, :cve_lookup_req_opts, plug: plug)

    Application.put_env(:ravner, :repo_scan_lookup,
      nvd_enabled: false,
      ghsa_enabled: false,
      threat_enabled: false,
      osv: [post: post]
    )
  end

  test "a repository with no lockfile is unverified, never clean", %{admin: admin, domain: domain} do
    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          domain_id: domain.id,
          url: "https://bitbucket.org/testorg/empty-repo",
          provider: "bitbucket",
          external_id: "empty-repo",
          kind: "app"
        },
        actor: admin
      )

    stub_bitbucket_files(%{})
    stub_osv_responses(%{})

    assert {:ok, %{repository: updated_repo, vulnerabilities: []}} =
             RepoScanner.scan_repository(repo.id)

    # No assessable lockfile means no evidence, so the repo is unverified, not clean.
    assert updated_repo.scan_status == "unverified"
    assert updated_repo.vulnerability_count == 0
    assert updated_repo.last_scanned_at != nil
    assert SecurityScans.list_repository_vulnerabilities(repo.id) == []
  end

  test "scans mix.lock, detects CVEs, updates repo counters, and creates domain security scan",
       %{admin: admin, domain: domain} do
    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          domain_id: domain.id,
          url: "https://bitbucket.org/testorg/elixir-app",
          provider: "bitbucket",
          external_id: "elixir-app",
          kind: "api"
        },
        actor: admin
      )

    mix_lock_content = """
    %{
      "plug": {:hex, :plug, "1.14.0", "hash", [:mix], [], "hexpm", "hash"},
      "decimal": {:hex, :decimal, "2.2.0", "hash", [:mix], [], "hexpm", "hash"}
    }
    """

    stub_bitbucket_files(%{"mix.lock" => mix_lock_content})

    stub_osv_responses(%{
      {"plug", "1.14.0"} => [
        %{
          "id" => "GHSA-plug-test-1234",
          "aliases" => ["CVE-2023-99999"],
          "summary" => "Header parsing vulnerability in Plug",
          "details" => "Detailed description of vulnerability in Plug",
          "affected" => [
            %{
              "package" => %{"name" => "plug", "ecosystem" => "Hex"},
              "ranges" => [
                %{
                  "type" => "ECOSYSTEM",
                  "events" => [
                    %{"introduced" => "1.0.0"},
                    %{"fixed" => "1.14.1"}
                  ]
                }
              ],
              "severity" => [
                %{"type" => "CVSS_V3", "score" => "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"}
              ]
            }
          ]
        }
      ]
    })

    assert {:ok, %{repository: updated_repo, vulnerabilities: vulns}} =
             RepoScanner.scan_repository(repo.id)

    assert updated_repo.scan_status == "vulnerable"
    assert updated_repo.vulnerability_count == 1
    assert updated_repo.critical_vuln_count == 1
    assert length(vulns) == 1

    # Supply checks are stored with the scan. mix.lock carries no licences, so the
    # licence check stays partial. IaC was listed and found nothing to audit.
    scan = Repo.get_by!(Ravner.Scans.ProjectRepositoryScan, project_repository_id: repo.id)
    assert scan.supply_checks["license"]["coverage"] == "partial"
    assert Enum.any?(scan.supply_checks["license"]["gaps"], &(&1 =~ "mix.lock"))
    assert scan.supply_checks["iac"]["coverage"] == "complete"
    assert scan.supply_checks["iac"]["gaps"] == []

    [v] = vulns
    assert v.cve_id == "CVE-2023-99999"
    assert v.package_name == "plug"
    assert v.package_version == "1.14.0"
    assert v.ecosystem == "Hex"
    assert v.severity == "critical"
    assert v.fixed_version == "1.14.1"
    assert v.manifest_file == "mix.lock"
    assert v.policy_decision == "BLOCK"
    assert v.matched_rule == "critical-production"
    assert v.accepted_risk == false
    assert is_list(v.decision_reasons) and v.decision_reasons != []

    # Verify persisted in database
    persisted = SecurityScans.list_repository_vulnerabilities(repo.id)
    assert length(persisted) == 1
    assert hd(persisted).cve_id == "CVE-2023-99999"

    # ADR 0026: repository vulnerabilities are stored solely in project_repository_vulnerabilities
    # (no shadow repo_sca rows in security_scans) and surfaced via unified_findings_for_domain/1
    shadow_scans =
      SecurityScan
      |> where(domain_id: ^domain.id, tool: "repo_sca")
      |> Repo.all()

    assert shadow_scans == []

    unified = SecurityScans.unified_findings_for_domain(domain.id)
    assert length(unified) == 1
    assert hd(unified).severity == "critical"
    assert hd(unified).detail["source"] == "repo_sca"
    assert hd(unified).detail["cve"] == "CVE-2023-99999"

    # The domain risk is recalculated from the new repository counters, so the critical
    # finding is reflected in the stored posture.
    meta = Repo.get_by!(Ravner.Domains.DomainMetadata, domain_id: domain.id)
    assert meta.risk_grade != nil
    assert Enum.any?(meta.risk_drivers || [], &(&1 =~ ~r/critical/i))
  end

  test "returns error when repository cannot be resolved" do
    assert {:error, "Repository 999999 not found"} = RepoScanner.scan_repository(999_999)
  end

  test "repeated repo and surface scans neither overwrite nor duplicate findings",
       %{admin: admin, domain: domain} do
    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          domain_id: domain.id,
          url: "https://bitbucket.org/testorg/stable-app",
          provider: "bitbucket",
          external_id: "stable-app",
          kind: "api"
        },
        actor: admin
      )

    stub_bitbucket_files(%{
      "mix.lock" => ~s(%{"plug": {:hex, :plug, "1.14.0", "hash", [:mix], [], "hexpm", "hash"}})
    })

    stub_osv_responses(%{
      {"plug", "1.14.0"} => [
        %{
          "id" => "GHSA-stable-0001",
          "aliases" => ["CVE-2024-00001"],
          "summary" => "Test vulnerability",
          "affected" => [
            %{
              "package" => %{"name" => "plug", "ecosystem" => "Hex"},
              "ranges" => [
                %{
                  "type" => "ECOSYSTEM",
                  "events" => [%{"introduced" => "1.0.0"}, %{"fixed" => "1.14.1"}]
                }
              ],
              "severity" => [
                %{"type" => "CVSS_V3", "score" => "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"}
              ]
            }
          ]
        }
      ]
    })

    repo_cves = fn ->
      domain.id
      |> SecurityScans.unified_findings_for_domain()
      |> Enum.filter(&(&1.detail["source"] == "repo_sca"))
      |> Enum.map(& &1.detail["cve"])
    end

    surface_scan = fn cve ->
      {:ok, scan} =
        SecurityScans.create_scan(%{
          domain_id: domain.id,
          tool: "security_scan",
          status: "completed",
          progress: 100
        })

      {:ok, _} =
        SecurityScans.create_finding(%{
          security_scan_id: scan.id,
          severity: "high",
          title: "Surface finding",
          target: domain.name,
          detail: %{"source" => "osv.dev", "cve" => cve}
        })

      scan
    end

    # 1. Repo scan creates one repo CVE.
    assert {:ok, _} = RepoScanner.scan_repository(repo.id)
    assert repo_cves.() == ["CVE-2024-00001"]

    # 2. Surface scan does not remove the repo finding.
    surface_scan.("CVE-2024-99999")
    findings = SecurityScans.unified_findings_for_domain(domain.id)
    assert Enum.count(findings, &(&1.detail["source"] == "repo_sca")) == 1
    assert Enum.count(findings, &(&1.detail["cve"] == "CVE-2024-99999")) == 1
    assert SecurityScans.repository_finding_count(domain.id) == 1

    # 3. A second surface scan replaces the first one, not adds to it.
    surface_scan.("CVE-2024-99998")
    findings = SecurityScans.unified_findings_for_domain(domain.id)
    assert Enum.count(findings, &(&1.detail["source"] == "repo_sca")) == 1
    refute Enum.any?(findings, &(&1.detail["cve"] == "CVE-2024-99999"))
    assert Enum.count(findings, &(&1.detail["cve"] == "CVE-2024-99998")) == 1

    # 4. Repeating the repo scan keeps one stored row per CVE.
    assert {:ok, _} = RepoScanner.scan_repository(repo.id)
    assert length(SecurityScans.list_repository_vulnerabilities(repo.id)) == 1
    assert repo_cves.() == ["CVE-2024-00001"]
  end

  describe "partial or failed manifest fetch never replaces prior results" do
    @plug_vuln %{
      {"plug", "1.14.0"} => [
        %{
          "id" => "GHSA-plug-partial-1",
          "aliases" => ["CVE-2023-88888"],
          "summary" => "Plug issue",
          "affected" => [
            %{
              "package" => %{"name" => "plug", "ecosystem" => "Hex"},
              "ranges" => [
                %{
                  "type" => "ECOSYSTEM",
                  "events" => [%{"introduced" => "1.0.0"}, %{"fixed" => "1.14.1"}]
                }
              ]
            }
          ]
        }
      ]
    }

    @good_lock ~s|%{\n  "plug": {:hex, :plug, "1.14.0", "hash", [:mix], [], "hexpm", "hash"}\n}\n|

    defp stub_bitbucket_with_failing(files_map, failing_suffix, status) do
      plug = fn conn -> respond_with_file(conn, files_map, failing_suffix, status) end

      Application.put_env(:ravner, :bitbucket_req_opts, plug: plug)
    end

    defp respond_with_file(conn, files_map, failing_suffix, status) do
      path = conn.request_path

      if String.ends_with?(path, "/" <> failing_suffix) do
        json_response(conn, status, %{"error" => %{"message" => "boom"}})
      else
        case Enum.find(files_map, fn {f, _} -> String.ends_with?(path, "/" <> f) end) do
          {_, content} ->
            conn
            |> Plug.Conn.put_resp_content_type("text/plain")
            |> Plug.Conn.send_resp(200, content)

          nil ->
            json_response(conn, 404, %{"error" => %{"message" => "Not found"}})
        end
      end
    end

    defp json_response(conn, status, body) do
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(status, Jason.encode!(body))
    end

    defp create_partial_test_repo(admin, domain, slug) do
      {:ok, repo} =
        Inventory.create_project_repository(
          %{
            domain_id: domain.id,
            url: "https://bitbucket.org/testorg/#{slug}",
            provider: "bitbucket",
            external_id: slug,
            kind: "api"
          },
          actor: admin
        )

      repo
    end

    test "a failed lockfile fetch keeps prior CVEs and reports an error", %{
      admin: admin,
      domain: domain
    } do
      repo = create_partial_test_repo(admin, domain, "partial-fetch")

      stub_bitbucket_files(%{"mix.lock" => @good_lock})
      stub_osv_responses(@plug_vuln)
      assert {:ok, _} = RepoScanner.scan_repository(repo.id)
      assert [_] = SecurityScans.list_repository_vulnerabilities(repo.id)

      stub_bitbucket_with_failing(%{}, "mix.lock", 500)
      assert {:error, _} = RepoScanner.scan_repository(repo.id)

      assert [_] = SecurityScans.list_repository_vulnerabilities(repo.id)
      assert Repo.get!(Ravner.Inventory.ProjectRepository, repo.id).scan_status == "error"
    end

    test "an unparsable lockfile is not a clean result and keeps prior CVEs", %{
      admin: admin,
      domain: domain
    } do
      repo = create_partial_test_repo(admin, domain, "partial-parse")

      stub_bitbucket_files(%{"mix.lock" => @good_lock})
      stub_osv_responses(@plug_vuln)
      assert {:ok, _} = RepoScanner.scan_repository(repo.id)
      assert [_] = SecurityScans.list_repository_vulnerabilities(repo.id)

      stub_bitbucket_files(%{"mix.lock" => "<<<garbage that is not a lockfile>>>"})
      assert {:ok, _} = RepoScanner.scan_repository(repo.id)

      # The unparsed lockfile makes the scan incomplete: it must never read as complete,
      # and the CVE found by the earlier complete scan is kept, not erased.
      latest_scan =
        Repo.one!(
          from s in Ravner.Scans.ProjectRepositoryScan,
            where: s.project_repository_id == ^repo.id,
            order_by: [desc: s.id],
            limit: 1
        )

      refute latest_scan.completeness == "complete"
      assert [_] = SecurityScans.list_repository_vulnerabilities(repo.id)
      assert Repo.get!(Ravner.Inventory.ProjectRepository, repo.id).scan_status == "incomplete"
    end

    test "a later complete scan replaces kept CVEs once the lockfile is readable again", %{
      admin: admin,
      domain: domain
    } do
      repo = create_partial_test_repo(admin, domain, "partial-recover")

      stub_bitbucket_files(%{"mix.lock" => @good_lock})
      stub_osv_responses(@plug_vuln)
      assert {:ok, _} = RepoScanner.scan_repository(repo.id)
      assert [_] = SecurityScans.list_repository_vulnerabilities(repo.id)

      stub_bitbucket_files(%{"mix.lock" => "<<<garbage>>>"})
      assert {:ok, _} = RepoScanner.scan_repository(repo.id)
      assert [_] = SecurityScans.list_repository_vulnerabilities(repo.id)

      # Plug is gone from the lockfile and the scan is complete: the old CVE must go.
      stub_bitbucket_files(%{
        "mix.lock" =>
          ~s|%{\n  "decimal": {:hex, :decimal, "2.2.0", "hash", [:mix], [], "hexpm", "hash"}\n}\n|
      })

      assert {:ok, _} = RepoScanner.scan_repository(repo.id)
      assert SecurityScans.list_repository_vulnerabilities(repo.id) == []
      assert Repo.get!(Ravner.Inventory.ProjectRepository, repo.id).scan_status == "clean"
    end
  end
end
