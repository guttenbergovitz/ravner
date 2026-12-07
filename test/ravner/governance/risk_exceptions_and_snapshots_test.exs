defmodule Ravner.Governance.RiskExceptionsAndSnapshotsTest do
  use Ravner.DataCase, async: false

  alias Ravner.{AccountsFixtures, Domains}
  alias Ravner.Governance.{ExecutiveReport, RiskExceptions, RiskSnapshots}
  alias Ravner.Workers.PortfolioRiskSnapshotWorker

  test "creates, renews, revokes, and expires RiskExceptions and surfaces active ones in Renewals" do
    admin = AccountsFixtures.user_fixture(%{role: :admin})
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    expires_at = DateTime.add(now, 20 * 86_400, :second)

    {:ok, ex} =
      RiskExceptions.create_risk_exception(
        %{
          target_type: "application",
          target_id: 101,
          finding_ref: "CVE-2026-9999",
          title: "Legacy OpenSSL waiver",
          justification: "Compensating WAF rule active until Q3 upgrade",
          expires_at: expires_at
        },
        actor: admin
      )

    assert ex.status == "active"
    assert ex.approved_by_id == admin.id

    renewals = Domains.list_renewals()
    assert Enum.any?(renewals, &(&1.id == "risk:#{ex.id}" and &1.kind == :risk_exception))

    {:ok, renewed} =
      RiskExceptions.renew_risk_exception(
        ex,
        DateTime.add(now, 90 * 86_400, :second),
        "Extended after Q3 deferral",
        actor: admin
      )

    assert renewed.status == "active"

    {:ok, revoked} = RiskExceptions.revoke_risk_exception(renewed, "Patched early", actor: admin)
    assert revoked.status == "revoked"
    refute is_nil(revoked.revoked_at)

    # Past-due active exception is swept to expired
    {:ok, past_ex} =
      RiskExceptions.create_risk_exception(
        %{
          target_type: "domain",
          target_id: 202,
          finding_ref: "ssl_legacy",
          title: "Expired waiver",
          justification: "Temporary",
          expires_at: DateTime.add(now, -2 * 86_400, :second)
        },
        actor: admin
      )

    assert RiskExceptions.expire_overdue_exceptions() == 1
    assert RiskExceptions.get_risk_exception!(past_ex.id).status == "expired"
  end

  test "captures idempotent daily PortfolioRiskSnapshot and builds ExecutiveReport markdown" do
    today = Date.utc_today()
    yesterday = Date.add(today, -1)

    {:ok, s1} = RiskSnapshots.capture_snapshot(yesterday)
    {:ok, s2} = RiskSnapshots.capture_snapshot(today)
    {:ok, s2_again} = RiskSnapshots.capture_snapshot(today)

    assert s2.id == s2_again.id
    assert length(RiskSnapshots.list_recent_snapshots(30)) >= 2
    assert is_integer(RiskSnapshots.score_delta([s1, s2]))

    assert :ok == PortfolioRiskSnapshotWorker.perform(%Oban.Job{args: %{}})

    report = ExecutiveReport.build()
    md = ExecutiveReport.to_markdown(report)
    assert md =~ "# Ravner Executive Readiness Report"
    assert md =~ "Composite Risk Score"
  end
end
