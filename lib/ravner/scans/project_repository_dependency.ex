defmodule Ravner.Scans.ProjectRepositoryDependency do
  @moduledoc """
  One package in a repository's dependency graph for a given scan.
  Keeps direct/transitive status, depth and edges so a vulnerability can be
  traced back to the direct dependency that pulled it in.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias Ravner.Inventory.ProjectRepository
  alias Ravner.Scans.ProjectRepositoryScan

  @types ~w(production development)
  @scan_statuses ~w(scanned failed skipped unsupported)

  schema "project_repository_dependencies" do
    belongs_to :scan, ProjectRepositoryScan
    belongs_to :project_repository, ProjectRepository

    field :name, :string
    field :version, :string
    field :ecosystem, :string
    field :dependency_type, :string
    field :direct, :boolean, default: false
    field :depth, :integer
    field :depends_on, {:array, :string}, default: []
    field :parents, {:array, :string}, default: []
    field :ambiguous, :boolean, default: false
    field :scan_status, :string, default: "scanned"
    field :scan_error, :string
    field :manifest_file, :string

    timestamps(type: :utc_datetime)
  end

  @doc "Changeset for one graph node."
  def changeset(dep, attrs) do
    dep
    |> cast(attrs, [
      :scan_id,
      :project_repository_id,
      :name,
      :version,
      :ecosystem,
      :dependency_type,
      :direct,
      :depth,
      :depends_on,
      :parents,
      :ambiguous,
      :scan_status,
      :scan_error,
      :manifest_file
    ])
    |> validate_required([:scan_id, :project_repository_id, :name, :version, :ecosystem])
    |> validate_inclusion(:dependency_type, @types)
    |> validate_inclusion(:scan_status, @scan_statuses)
    |> foreign_key_constraint(:scan_id)
    |> foreign_key_constraint(:project_repository_id)
  end
end
