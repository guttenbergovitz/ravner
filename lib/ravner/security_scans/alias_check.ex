defmodule Ravner.SecurityScans.AliasCheck do
  @moduledoc """
  Looks for forgotten DNS aliases on the domains the security scan leaves out: archived ones,
  placeholders and redirects. A site is often switched off while its CNAME record stays.

  The result is stored as an `alias_check` scan that measured only the alias. It is merged
  with the other results of the domain, but never counts as a security scan. A failed lookup
  stores nothing, so the previous result stays.
  """

  import Ecto.Query

  alias Ravner.Domains.Domain
  alias Ravner.Repo
  alias Ravner.Scans.AliasAudit
  alias Ravner.SecurityScans
  alias Ravner.SecurityScans.{FindingHistory, ScanFinding, SecurityScan}

  @tool "alias_check"
  @days 7

  @doc """
  Domains to check now: last checked a week ago or never. One with a problem is checked
  every day, so a fix shows soon.
  """
  @spec due_domain_ids() :: [integer()]
  def due_domain_ids do
    recent =
      from(s in SecurityScan,
        left_join: f in ScanFinding,
        on: f.security_scan_id == s.id,
        where: s.domain_id == parent_as(:domain).id and s.tool == @tool,
        where: s.inserted_at > ago(@days, "day") and is_nil(f.id)
      )

    from(d in Domain,
      as: :domain,
      where:
        d.lifecycle_state not in ^Domain.scannable_states() or d.technical_status == :redirect,
      where: not exists(recent),
      order_by: d.id,
      select: d.id
    )
    |> Repo.all()
  end

  @spec run(integer()) :: {:ok, SecurityScan.t()} | {:error, term()}
  def run(domain_id) do
    with %Domain{name: name} <- Repo.get(Domain, domain_id) || {:error, "Domain not found"},
         {:ok, findings} <- AliasAudit.audit(name),
         {:ok, scan} <- store(domain_id, name, findings) do
      FindingHistory.record_domain_scan(scan)
      SecurityScans.prune_old_scans(domain_id)
      SecurityScans.broadcast_scan_changed(domain_id)
      {:ok, scan}
    end
  end

  defp store(domain_id, name, findings) do
    now = DateTime.utc_now()

    attrs = %{
      domain_id: domain_id,
      tool: @tool,
      status: "completed",
      target: name,
      progress: 100,
      started_at: now,
      completed_at: now,
      summary: if(findings == [], do: "DNS alias is fine", else: "DNS alias leads nowhere"),
      coverage: %{"mode" => "alias", "phases" => %{"dns_alias" => %{"status" => "ok"}}}
    }

    Repo.transaction(fn ->
      with {:ok, scan} <- SecurityScans.create_scan(attrs),
           {:ok, _count} <- SecurityScans.create_findings_batch(scan.id, findings) do
        scan
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Open alias problems of domains that portfolio totals leave out, most serious first.
  `:domain_ids` limits them to what a user may see.
  """
  @spec open_problems(keyword()) :: [map()]
  def open_problems(opts \\ []) do
    query =
      from(h in FindingHistory,
        join: d in Domain,
        on: d.id == h.domain_id,
        where: h.phase == "dns_alias" and is_nil(h.resolved_at),
        where: d.lifecycle_state not in ^Domain.scannable_states(),
        order_by: [
          fragment("CASE ? WHEN 'high' THEN 0 WHEN 'medium' THEN 1 ELSE 2 END", h.severity),
          d.name
        ],
        select: %{
          domain_id: d.id,
          domain_name: d.name,
          lifecycle_state: d.lifecycle_state,
          severity: h.severity,
          title: h.title,
          first_seen_at: h.first_seen_at
        }
      )

    case opts[:domain_ids] do
      ids when is_list(ids) -> where(query, [h], h.domain_id in ^ids)
      nil -> query
    end
    |> Repo.all()
  end
end
