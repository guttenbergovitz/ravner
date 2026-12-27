defmodule Ravner.Workers.AliasCheckDispatcher do
  @moduledoc "Queues the DNS alias check for domains the security scan leaves out."
  use Oban.Worker, queue: :default

  alias Ravner.SecurityScans.AliasCheck
  alias Ravner.Workers.ScanWorker

  @impl Oban.Worker
  def perform(_job) do
    # Behind all other scans. One by one, because a bulk insert skips the uniqueness check.
    for id <- AliasCheck.due_domain_ids() do
      %{domain_id: id, scan_type: "dns_alias"} |> ScanWorker.new(priority: 9) |> Oban.insert!()
    end

    :ok
  end
end
