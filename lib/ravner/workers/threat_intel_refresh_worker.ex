defmodule Ravner.Workers.ThreatIntelRefreshWorker do
  @moduledoc """
  Refreshes the CISA KEV catalogue cache once a day, so scans read it from the
  database. A failed refresh keeps the previous catalogue until it goes stale.
  """

  use Oban.Worker, queue: :default, max_attempts: 3, unique: [period: 3_600]

  require Logger

  alias Ravner.Vulns.ThreatCache

  @impl Oban.Worker
  def perform(_job) do
    case ThreatCache.refresh_kev() do
      {:ok, cat} ->
        Logger.info("KEV catalogue refreshed: #{map_size(cat.entries)} entries")
        :ok

      {:error, reason} ->
        Logger.warning("KEV catalogue refresh failed: #{inspect(reason)}")
        {:error, reason}
    end
  end
end
