defmodule Ravner.Governance.ComplianceNoScanTest do
  use Ravner.DataCase, async: false

  alias Ravner.Governance.ComplianceEvaluator

  # With no scans at all, "no data" must never read as a pass.
  test "vulnerability and secret controls are not assessed, not pass, when nothing was scanned" do
    eval = ComplianceEvaluator.evaluate("all")

    by_id = Map.new(eval.controls, &{&1.id, &1})

    assert by_id["vulnerability_management"].status == :not_assessed
    assert by_id["secret_leakage"].status == :not_assessed
    assert eval.not_assessed_count >= 2
  end

  test "an empty inventory and no certificates are not reported as clean" do
    by_id = Map.new(ComplianceEvaluator.evaluate("all").controls, &{&1.id, &1})

    assert by_id["asset_inventory"].status == :not_assessed
    assert by_id["ssl_hygiene"].status == :not_assessed
  end

  test "every check says what it does not show, and there is no overall score" do
    eval = ComplianceEvaluator.evaluate("all")

    assert Enum.all?(eval.controls, &(&1.limit != ""))
    refute Map.has_key?(eval, :overall_score)
  end
end
