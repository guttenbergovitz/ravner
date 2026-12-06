defmodule Ravner.Admin.SystemOps do
  @moduledoc """
  Domain facade for administrative system health checks, external scanner CLI
  status probes, and Oban background job management.

  Keeps `Ravner.Repo` and `Ravner.SystemCommand` encapsulated behind the `Ravner`
  boundary so `RavnerWeb` never touches database or OS execution primitives directly.
  """

  import Ecto.Query

  alias Ravner.Domains.{Domain, DomainMetadata}
  alias Ravner.{Repo, SystemCommand}

  @spec check_database() :: %{status: :ok} | %{status: :error, message: String.t()}
  def check_database do
    Repo.query!("SELECT 1")
    %{status: :ok}
  rescue
    e -> %{status: :error, message: Exception.message(e)}
  end

  @spec last_completed_scan_at(String.t()) :: DateTime.t() | NaiveDateTime.t() | nil
  def last_completed_scan_at(table) when is_binary(table) do
    Repo.one(from(s in table, where: s.status == "completed", select: max(s.completed_at)))
  end

  @spec update_nuclei_templates(non_neg_integer()) :: SystemCommand.result()
  def update_nuclei_templates(timeout) do
    SystemCommand.run_with_timeout("nuclei", ["-update-templates"], timeout)
  end

  @spec update_wappalyzer_technologies_async(pid()) :: DynamicSupervisor.on_start_child()
  def update_wappalyzer_technologies_async(notify_pid) when is_pid(notify_pid) do
    Ravner.Scans.run_async(fn ->
      result = Ravner.Workers.TechnologiesUpdateWorker.perform(%Oban.Job{})
      send(notify_pid, {:wappalyzer_technologies_updated, result})
    end)
  end

  @spec check_lonkero_status() :: %{available?: boolean(), version: String.t() | nil}
  def check_lonkero_status do
    available? = System.find_executable("lonkero") != nil

    version =
      if available? do
        case SystemCommand.run_with_timeout("lonkero", ["version"], 5_000) do
          {out, 0} ->
            out |> String.trim() |> String.split("\n") |> List.first() || "unknown"

          _ ->
            "unknown"
        end
      else
        nil
      end

    %{available?: available?, version: version}
  end

  @spec check_pa11y() :: {boolean(), String.t() | nil}
  def check_pa11y do
    case System.find_executable("pa11y") do
      nil ->
        {false, nil}

      _path ->
        case SystemCommand.run_with_timeout("pa11y", ["--version"], 5_000) do
          {version, 0} -> {true, String.trim(version)}
          _ -> {true, "unknown"}
        end
    end
  end

  @spec delete_job!(integer() | String.t()) :: Oban.Job.t()
  def delete_job!(id) do
    Oban.Job
    |> Repo.get!(id)
    |> Repo.delete!()
  end

  @spec cancel_all_executing_jobs() :: non_neg_integer()
  def cancel_all_executing_jobs do
    executing_jobs =
      Oban.Job
      |> where([j], j.state == "executing")
      |> Repo.all()

    Enum.each(executing_jobs, fn job -> Oban.cancel_job(job.id) end)
    length(executing_jobs)
  end

  @spec list_jobs_snapshot(keyword()) :: %{
          jobs: [Oban.Job.t()],
          stats: %{optional(String.t()) => non_neg_integer()},
          domain_names: %{optional(integer()) => String.t()},
          executing_by_worker: %{optional(String.t()) => non_neg_integer()}
        }
  def list_jobs_snapshot(opts \\ []) do
    show_dispatchers = Keyword.get(opts, :show_dispatchers, false)
    worker_filter = Keyword.get(opts, :worker_filter)

    query =
      Oban.Job
      |> then(fn q ->
        if show_dispatchers, do: q, else: where(q, [j], not like(j.worker, "%Dispatcher"))
      end)
      |> then(fn q ->
        if worker_filter, do: where(q, [j], like(j.worker, ^"%#{worker_filter}%")), else: q
      end)

    jobs =
      query
      |> order_by([j], desc: j.id)
      |> limit(100)
      |> Repo.all()

    domain_ids =
      jobs
      |> Enum.map(fn job -> job.args["domain_id"] end)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    domain_names =
      if domain_ids != [] do
        from(d in Domain, where: d.id in ^domain_ids, select: {d.id, d.name})
        |> Repo.all()
        |> Map.new()
      else
        %{}
      end

    stats =
      Oban.Job
      |> group_by([j], j.state)
      |> select([j], {j.state, count(j.id)})
      |> Repo.all()
      |> Enum.into(%{})

    executing_by_worker =
      Oban.Job
      |> where([j], j.state == "executing")
      |> group_by([j], j.worker)
      |> select([j], {j.worker, count(j.id)})
      |> Repo.all()
      |> Map.new()

    %{
      jobs: jobs,
      stats: stats,
      domain_names: domain_names,
      executing_by_worker: executing_by_worker
    }
  end

  @spec list_job_schedules() :: [DomainMetadata.t()]
  def list_job_schedules do
    from(m in DomainMetadata,
      join: d in assoc(m, :domain),
      where:
        not is_nil(m.scan_interval_days) or
          not is_nil(m.heartbeat_interval_minutes) or
          not is_nil(m.http_scan_interval_days) or
          not is_nil(m.dns_scan_interval_days),
      order_by: [asc: d.name],
      preload: [domain: d]
    )
    |> Repo.all()
  end
end
