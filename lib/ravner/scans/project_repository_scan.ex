defmodule Ravner.Scans.ProjectRepositoryScan do
  @moduledoc """
  One SCA run over a repository. Records how complete the run was (resolution,
  coverage, threat-intel status) so a partial scan can never look like a clean one.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Ravner.Inventory.ProjectRepository

  @completeness ~w(complete partial ambiguous unknown)
  @input_kinds ~w(lockfile manifest)

  schema "project_repository_scans" do
    belongs_to :project_repository, ProjectRepository

    field :lock_file, :string
    field :lock_file_hash, :string
    field :input_kind, :string
    field :completeness, :string, default: "unknown"
    field :resolution, :map, default: %{}
    field :coverage, :map, default: %{}
    field :supply_checks, :map, default: %{}
    field :threat_intel, :map, default: %{}
    field :totals, :map, default: %{}
    field :policy_decision, :string
    field :scanned_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for a scan run."
  def changeset(scan, attrs) do
    scan
    |> cast(attrs, [
      :supply_checks,
      :project_repository_id,
      :lock_file,
      :lock_file_hash,
      :input_kind,
      :completeness,
      :resolution,
      :coverage,
      :threat_intel,
      :totals,
      :policy_decision,
      :scanned_at
    ])
    |> validate_required([:project_repository_id, :scanned_at, :completeness])
    |> validate_inclusion(:completeness, @completeness)
    |> validate_inclusion(:input_kind, @input_kinds)
    |> foreign_key_constraint(:project_repository_id)
  end
end
