defmodule Ravner.Domains.LandingPulseTest do
  use Ravner.DataCase, async: true

  alias Ravner.A11y.A11yScan
  alias Ravner.Domains
  alias Ravner.DomainsFixtures
  alias Ravner.Repo

  defp a11y_scan!(domain, violations) do
    Repo.insert!(%A11yScan{
      domain_id: domain.id,
      url: "https://#{domain.name}",
      standard: "WCAG2AA",
      status: "completed",
      violations_count: violations,
      started_at: DateTime.utc_now(:second)
    })
  end

  # The landing reflects the current state: the latest completed scan of a domain decides.
  test "an older clean scan does not make a domain compliant after a later violating scan" do
    domain = DomainsFixtures.domain_fixture()
    a11y_scan!(domain, 0)
    a11y_scan!(domain, 4)

    pulse = Domains.landing_pulse_counts()

    assert pulse.a11y_scanned == 1
    assert pulse.a11y_compliant == 0
  end

  test "a later clean scan makes the domain compliant" do
    domain = DomainsFixtures.domain_fixture()
    a11y_scan!(domain, 4)
    a11y_scan!(domain, 0)

    pulse = Domains.landing_pulse_counts()

    assert pulse.a11y_scanned == 1
    assert pulse.a11y_compliant == 1
  end
end
