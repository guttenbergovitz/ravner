defmodule Ravner.Scans.ProjectRepositoryScanTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.{ProjectRepositoryDependency, ProjectRepositoryScan}

  @now ~U[2026-12-17 12:00:00Z]

  describe "ProjectRepositoryScan.changeset/2" do
    test "accepts a complete lockfile scan" do
      cs =
        ProjectRepositoryScan.changeset(%ProjectRepositoryScan{}, %{
          project_repository_id: 1,
          scanned_at: @now,
          completeness: "complete",
          input_kind: "lockfile",
          coverage: %{"total_packages" => 5, "failed_packages" => 0}
        })

      assert cs.valid?
    end

    test "rejects an unknown completeness value" do
      cs =
        ProjectRepositoryScan.changeset(%ProjectRepositoryScan{}, %{
          project_repository_id: 1,
          scanned_at: @now,
          completeness: "clean"
        })

      refute cs.valid?
      assert {"is invalid", _} = cs.errors[:completeness]
    end

    test "requires scanned_at" do
      cs =
        ProjectRepositoryScan.changeset(%ProjectRepositoryScan{}, %{
          project_repository_id: 1
        })

      refute cs.valid?
      assert {"can't be blank", _} = cs.errors[:scanned_at]
    end
  end

  describe "ProjectRepositoryDependency.changeset/2" do
    test "keeps direct flag, depth and edges" do
      cs =
        ProjectRepositoryDependency.changeset(%ProjectRepositoryDependency{}, %{
          scan_id: 1,
          project_repository_id: 1,
          name: "qs",
          version: "6.5.2",
          ecosystem: "npm",
          dependency_type: "production",
          direct: false,
          depth: 2,
          parents: ["body-parser@1.20.1"],
          depends_on: []
        })

      assert cs.valid?
      assert Ecto.Changeset.get_field(cs, :depth) == 2
      assert Ecto.Changeset.get_field(cs, :direct) == false
    end

    test "rejects unknown scan status" do
      cs =
        ProjectRepositoryDependency.changeset(%ProjectRepositoryDependency{}, %{
          scan_id: 1,
          project_repository_id: 1,
          name: "qs",
          version: "6.5.2",
          ecosystem: "npm",
          scan_status: "maybe"
        })

      refute cs.valid?
    end
  end
end
