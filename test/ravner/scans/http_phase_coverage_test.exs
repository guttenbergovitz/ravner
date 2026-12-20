defmodule Ravner.Scans.HttpPhaseCoverageTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Coverage

  # A failed HTTP probe does not stop the scan, so its phase must lower the reliability.
  test "light scan with a failed HTTP probe is partial, not complete" do
    coverage = %{
      "mode" => "light",
      "phases" => %{
        "http_probe" => %{"status" => "error", "reason" => "connection refused"},
        "curated_probes" => %{"status" => "ok"},
        "cve" => %{"status" => "ok"},
        "tls_headers" => %{"status" => "ok"},
        "port_probe" => %{"status" => "ok"}
      }
    }

    assert Coverage.reliability(coverage) == "partial"
  end

  test "deep scan with a failed HTTP probe is partial, not complete" do
    coverage = %{
      "mode" => "heavy",
      "phases" => %{
        "http_probe" => %{"status" => "error", "reason" => "timeout"},
        "naabu" => %{"status" => "ok"},
        "scanner" => %{"status" => "ok", "name" => "nuclei"}
      }
    }

    assert Coverage.reliability(coverage) == "partial"
  end

  test "all phases ok is complete" do
    coverage = %{
      "mode" => "heavy",
      "phases" => %{
        "http_probe" => %{"status" => "ok"},
        "naabu" => %{"status" => "ok"},
        "scanner" => %{"status" => "ok", "name" => "nuclei"}
      }
    }

    assert Coverage.reliability(coverage) == "complete"
  end
end
