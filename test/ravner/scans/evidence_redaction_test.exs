defmodule Ravner.Scans.EvidenceRedactionTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.CuratedProbes

  test "credential values in an exposed config are not stored in the evidence" do
    body = "DB_HOST=db.internal\nDB_PASSWORD=hunter2-very-secret\nAPI_KEY=abc123xyz"

    evidence = CuratedProbes.evidence_snippet(body)

    refute evidence =~ "hunter2"
    refute evidence =~ "abc123xyz"
    assert evidence =~ "DB_HOST=db.internal"
    assert evidence =~ "[redacted]"
  end

  test "an AWS access key id is redacted" do
    evidence = CuratedProbes.evidence_snippet("aws = AKIAABCDEFGHIJKLMNOP")

    refute evidence =~ "AKIAABCDEFGHIJKLMNOP"
    assert evidence =~ "[redacted-aws-key]"
  end

  test "the snippet is capped at 250 characters" do
    assert String.length(CuratedProbes.evidence_snippet(String.duplicate("x", 1_000))) == 250
  end
end
