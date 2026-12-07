defmodule RavnerWeb.AdminLive.Jobs do
  use RavnerWeb, :live_view

  alias Ravner.Admin.SystemOps
  alias Ravner.Domains

  @worker_types %{
    "all" => nil,
    "domain_scan" => "DomainScanWorker",
    "a11y" => "A11yScanWorker",
    "lighthouse" => "LighthouseWorker",
    "uptime" => "UptimeWorker",
    "ssl" => "SslWorker",
    "dispatcher" => "Dispatcher"
  }

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Process.send_after(self(), :tick, 3000)
    end

    socket =
      socket
      |> assign(:active_tab, :queue)
      |> assign(:show_dispatchers, false)
      |> assign(:worker_filter, "all")
      |> assign(:domain_names, %{})
      |> fetch_jobs()
      |> fetch_schedules()

    {:ok, socket}
  end

  @impl true
  def handle_info(:tick, socket) do
    Process.send_after(self(), :tick, 5000)

    socket =
      socket
      |> fetch_jobs()
      |> fetch_schedules()

    {:noreply, socket}
  end

  @allowed_tabs %{
    "queue" => :queue,
    "schedules" => :schedules
  }

  @impl true
  def handle_event("set_tab", %{"tab" => tab}, socket) do
    case Map.fetch(@allowed_tabs, tab) do
      {:ok, active_tab} -> {:noreply, assign(socket, :active_tab, active_tab)}
      :error -> {:noreply, socket}
    end
  end

  @impl true
  def handle_event("toggle_dispatchers", _, socket) do
    socket =
      socket
      |> assign(:show_dispatchers, !socket.assigns.show_dispatchers)
      |> fetch_jobs()

    {:noreply, socket}
  end

  @impl true
  def handle_event("delete_job", %{"id" => id}, socket) do
    SystemOps.delete_job!(id)

    {:noreply, fetch_jobs(socket)}
  end

  @impl true
  def handle_event("cancel_job", %{"id" => id}, socket) do
    :ok = Oban.cancel_job(String.to_integer(id))
    {:noreply, fetch_jobs(socket) |> put_flash(:info, "Job cancelled.")}
  end

  @impl true
  def handle_event("cancel_all_executing", _, socket) do
    cancelled = SystemOps.cancel_all_executing_jobs()

    {:noreply,
     socket
     |> fetch_jobs()
     |> put_flash(:info, "Cancelled #{cancelled} executing job(s).")}
  end

  @impl true
  def handle_event("set_worker_filter", %{"filter" => filter}, socket) do
    {:noreply,
     socket
     |> assign(:worker_filter, filter)
     |> fetch_jobs()}
  end

  @impl true
  def handle_event("disable_schedule", %{"domain_id" => id}, socket) do
    id = String.to_integer(id)

    attrs = %{
      scan_interval_days: nil,
      heartbeat_interval_minutes: nil,
      http_scan_interval_days: nil,
      dns_scan_interval_days: nil
    }

    case Domains.upsert_domain_metadata(id, attrs) do
      {:ok, _} ->
        {:noreply, fetch_schedules(socket) |> put_flash(:info, "Schedules disabled for domain.")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Failed to disable schedules.")}
    end
  end

  defp fetch_jobs(socket) do
    worker_filter = Map.get(@worker_types, socket.assigns.worker_filter)

    %{
      jobs: jobs,
      stats: stats,
      domain_names: domain_names,
      executing_by_worker: executing_by_worker
    } =
      SystemOps.list_jobs_snapshot(
        show_dispatchers: socket.assigns.show_dispatchers,
        worker_filter: worker_filter
      )

    socket
    |> assign(:jobs, jobs)
    |> assign(:stats, stats)
    |> assign(:domain_names, domain_names)
    |> assign(:executing_by_worker, executing_by_worker)
    |> assign(:page_title, "Background Jobs")
  end

  defp fetch_schedules(socket) do
    assign(socket, :schedules, SystemOps.list_job_schedules())
  end
end
