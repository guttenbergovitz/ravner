defmodule Ravner.Scans.PrivateTargetScanTest do
  use Ravner.DataCase, async: true

  import Ecto.Query

  alias Ravner.Domains.Domain
  alias Ravner.DomainsFixtures
  alias Ravner.Repo
  alias Ravner.Scans.SecurityRunner
  alias Ravner.SecurityScans.SecurityScan

  # A domain pointing at a private address must not reach any scanner tool. The scan
  # ends failed with the refusal, never clean.
  for mode <- [:light, :heavy] do
    test "a #{mode} scan of a private target fails and runs no tool" do
      domain = DomainsFixtures.domain_fixture()
      Repo.update_all(from(d in Domain, where: d.id == ^domain.id), set: [name: "10.0.0.5"])

      assert {:error, reason} =
               SecurityRunner.run_security_scan_sync(domain.id, nil, unquote(mode))

      assert reason =~ "target refused"

      scan =
        Repo.one!(
          from s in SecurityScan,
            where: s.domain_id == ^domain.id,
            order_by: [desc: s.id],
            limit: 1
        )

      assert scan.status == "failed"
      assert scan.error_message =~ "target refused"
    end
  end
end
