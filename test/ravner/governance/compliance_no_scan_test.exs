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

  test "a not-assessed control adds no score points" do
    eval = ComplianceEvaluator.evaluate("all")
    passing = Enum.count(eval.controls, &(&1.status == :pass))
    partial = Enum.count(eval.controls, &(&1.status == :partial))
    total = length(eval.controls)

    assert eval.overall_score == round((passing * 100 + partial * 50) / total)
  end
end
