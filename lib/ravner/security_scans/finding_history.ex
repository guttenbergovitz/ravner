defmodule Ravner.SecurityScans.FindingHistory do
  @moduledoc """
  When each problem was first seen, disappeared and came back.

  A domain's problem is closed only when it is gone from the merged results and the scan
  that just finished ran that check completely. Repository rows already disappear only on
  complete evidence, so for repositories absence is enough.

  History starts when recording starts; earlier dates cannot be reconstructed. The first
  recording of a domain or repository leaves a "baseline" row (never open), so problems
  that existed before are not announced as new.
  """
  use Ecto.Schema

  import Ecto.Query
  require Logger

  alias Ravner.Notifications.FindingAlerts
  alias Ravner.Repo
  alias Ravner.SecurityScans
  alias Ravner.SecurityScans.SecurityScan

  schema "finding_history" do
    field :domain_id, :integer
    field :project_repository_id, :integer
    field :key, :string
    field :phase, :string
    field :severity, :string
    field :title, :string
    field :first_seen_at, :utc_datetime
    field :resolved_at, :utc_datetime
    field :reopened_at, :utc_datetime
    field :reopen_count, :integer, default: 0
  end

  @repository_sources ~w(repo_sca repo_secrets)
  # Titles of these are stable, while their target URL can flip between http and https.
  @title_only ~w(tls_audit headers_audit mail_audit alias_audit security_txt port_probe)

  @doc "Records the outcome of a finished surface scan."
  @spec record_domain_scan(SecurityScan.t()) :: :ok
  def record_domain_scan(%SecurityScan{domain_id: domain_id, coverage: coverage}) do
    safely(fn ->
      measured = measured_phases(coverage)

      findings =
        domain_id
        |> SecurityScans.surface_findings_for_domain()
        |> Enum.reject(&(source(&1) in @repository_sources))

      new = sync(:domain_id, domain_id, findings, &(&1.phase in measured))
      FindingAlerts.domain(domain_id, new)
    end)
  end

  @doc "Records what a repository has after a scan."
  @spec record_repository(struct()) :: :ok
  def record_repository(repository) do
    safely(fn ->
      # A false positive was never a problem: forget it rather than call it fixed.
      false_positives =
        repository.id
        |> Ravner.Inventory.list_repository_secrets(status: "false_positive")
        |> Enum.map(&hash(["secret", &1.rule_id, &1.file_path, &1.masked_value]))

      Repo.delete_all(
        from h in __MODULE__,
          where: h.project_repository_id == ^repository.id and h.key in ^false_positives
      )

      findings = SecurityScans.repository_findings(repository)
      new = sync(:project_repository_id, repository.id, findings, fn _ -> true end)
      FindingAlerts.repository(repository, new)
    end)
  end

  @doc """
  Puts `detail["history"]` on the findings that have a recorded history.
  """
  @spec annotate([map()], integer()) :: [map()]
  def annotate(findings, domain_id) do
    repository_ids =
      for %{detail: %{"repository_id" => id}} <- findings, uniq: true, do: id

    rows =
      from(h in __MODULE__,
        where:
          (h.domain_id == ^domain_id or h.project_repository_id in ^repository_ids) and
            is_nil(h.resolved_at)
      )
      |> Repo.all()
      |> Map.new(&{{&1.domain_id, &1.project_repository_id, &1.key}, &1})

    Enum.map(findings, fn finding ->
      case Map.get(rows, owner_key(finding, domain_id)) do
        nil ->
          finding

        row ->
          history = %{first_seen_at: row.first_seen_at, returned_at: row.reopened_at}
          %{finding | detail: Map.put(finding.detail || %{}, "history", history)}
      end
    end)
  end

  defp owner_key(finding, domain_id) do
    case finding.detail do
      %{"source" => source, "repository_id" => id} when source in @repository_sources ->
        {nil, id, key(finding)}

      _ ->
        {domain_id, nil, key(finding)}
    end
  end

  defp source(finding), do: (finding.detail || %{})["source"]

  # Identity of a problem across scans. A version bump that leaves a CVE in place is the
  # same problem, so versions and line numbers are left out.
  defp key(finding) do
    detail = finding.detail || %{}
    id = detail["cve"] || detail["osv_id"]

    case detail["source"] do
      "repo_sca" ->
        hash(["vuln", detail["ecosystem"], detail["tech"], id])

      "repo_secrets" ->
        hash(["secret", detail["rule_id"], detail["file_path"], detail["masked_value"]])

      source ->
        phase = SecurityScans.finding_phase(finding)

        cond do
          id -> hash([phase, id, detail["tech"]])
          source == "curated_probes" -> hash([phase, detail["path"]])
          source in @title_only -> hash([phase, finding.title])
          true -> hash([phase, finding.title, finding.target])
        end
    end
  end

  defp hash(parts) do
    :crypto.hash(:sha256, Enum.map_join(parts, "\n", &to_string/1))
    |> Base.encode16(case: :lower)
  end

  # A check counts as run only when nothing it should have covered was left unmeasured.
  defp measured_phases(%{"phases" => phases}) do
    for {name, %{"status" => "ok"} = phase} <- phases,
        Map.get(phase, "unmeasured", []) == [],
        do: name
  end

  defp measured_phases(_), do: []

  defp sync(owner, owner_id, findings, closable?) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    existing =
      __MODULE__
      |> where([h], field(h, ^owner) == ^owner_id)
      |> Repo.all()
      |> Map.new(&{&1.key, &1})

    current = findings |> Enum.map(&{key(&1), &1}) |> Enum.uniq_by(&elem(&1, 0))

    rows =
      Enum.map(current, fn {key, finding} ->
        old = Map.get(existing, key)
        returned? = old != nil and old.resolved_at != nil

        %{
          key: key,
          phase: phase(finding),
          severity: finding.severity,
          title: finding.title,
          first_seen_at: if(old, do: old.first_seen_at, else: now),
          resolved_at: nil,
          reopened_at: if(returned?, do: now, else: old && old.reopened_at),
          reopen_count:
            if(returned?, do: old.reopen_count + 1, else: (old && old.reopen_count) || 0)
        }
        |> Map.put(owner, owner_id)
      end)

    Repo.insert_all(__MODULE__, rows,
      on_conflict: {:replace_all_except, [:id, :first_seen_at]},
      conflict_target: [owner, :key]
    )

    present = MapSet.new(current, &elem(&1, 0))

    gone =
      for {key, row} <- existing,
          is_nil(row.resolved_at) and not MapSet.member?(present, key) and closable?.(row),
          do: row.id

    Repo.update_all(from(h in __MODULE__, where: h.id in ^gone), set: [resolved_at: now])

    if Map.has_key?(existing, "baseline") do
      new_or_returned(current, existing)
    else
      baseline =
        Map.put(
          %{
            key: "baseline",
            phase: "baseline",
            title: "baseline",
            first_seen_at: now,
            resolved_at: now
          },
          owner,
          owner_id
        )

      Repo.insert_all(__MODULE__, [baseline], on_conflict: :nothing)
      []
    end
  end

  defp new_or_returned(current, existing) do
    current
    |> Enum.filter(fn {key, _} ->
      case Map.get(existing, key) do
        nil -> true
        old -> not is_nil(old.resolved_at)
      end
    end)
    |> Enum.map(fn {key, finding} ->
      %{
        key: key,
        severity: finding.severity,
        title: finding.title,
        detail: finding.detail || %{}
      }
    end)
  end

  defp phase(finding) do
    case source(finding) do
      source when source in @repository_sources -> source
      _ -> SecurityScans.finding_phase(finding)
    end
  end

  # The scan results are already saved; a failure here must not turn the scan into an error.
  defp safely(fun) do
    fun.()
    :ok
  rescue
    error in [Postgrex.Error, DBConnection.ConnectionError] ->
      Logger.error("Finding history not recorded: #{Exception.message(error)}")
  end
end
