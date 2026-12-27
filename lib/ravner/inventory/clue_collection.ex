defmodule Ravner.Inventory.ClueCollection do
  @moduledoc """
  Light checks that feed `Ravner.Inventory.DiscoveryClues` for domains without an application:
  DNS records, and the answer of the site with its certificate.

  It leaves out the quick scan on purpose, because that one also asks outside services for
  subdomains and adds the ones it finds.
  """

  import Ecto.Query

  alias Ravner.Accounts.ScopeResolver
  alias Ravner.Domains.{Domain, DomainMetadata}
  alias Ravner.Repo
  alias Ravner.Scans
  alias Ravner.Workers.ScanWorker

  @fresh_days 7
  @checks ["dnsx", "httpx"]
  @waiting_states ~w(available scheduled executing retryable)

  @type status :: %{due: [integer()], checking: non_neg_integer()}

  @doc """
  From discovery rows: the domains to check now and how many are being checked. Only domains
  this user may scan count. A failed HTTP check is stored too, so a dead domain does not come
  back as due every time.
  """
  @spec status([map()], term()) :: status()
  def status(rows, scope) do
    ids =
      for %{application: nil, domain: domain} <- rows,
          Domain.scannable?(domain),
          ScopeResolver.can_scan_domain?(scope, domain),
          do: domain.id

    waiting = waiting_ids()
    checking = Enum.filter(ids, &(&1 in waiting))
    %{due: (ids -- checking) -- fresh_ids(ids), checking: length(checking)}
  end

  @doc "Queues the checks behind all other scans and returns the number of domains."
  @spec start([map()], term()) :: non_neg_integer()
  def start(rows, scope) do
    %{due: due} = status(rows, scope)

    # One by one, because inserting in bulk skips the check for a job that already waits.
    for id <- due, check <- @checks do
      {:ok, _job} = Scans.enqueue_domain_scan(id, check, priority: 9, user_id: scope.user.id)
    end

    length(due)
  end

  defp fresh_ids(ids) do
    from(m in DomainMetadata,
      where: m.domain_id in ^ids and m.http_scanned_at > ago(@fresh_days, "day"),
      select: m.domain_id
    )
    |> Repo.all()
  end

  defp waiting_ids do
    from(j in Oban.Job,
      where: j.worker == ^inspect(ScanWorker) and j.state in @waiting_states,
      where: fragment("?->>'scan_type'", j.args) in @checks,
      select: fragment("(?->>'domain_id')::bigint", j.args)
    )
    |> Repo.all()
  end
end
