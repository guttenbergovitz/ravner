defmodule Ravner.Domains.DashboardStats do
  @moduledoc """
  Encapsulates the complex aggregation and calculation logic for the dashboard statistics.
  Provides business-critical metrics including SSL status, infrastructure distribution,
  and governance gaps.
  """

  import Ecto.Query

  alias Ravner.Domains.Domain
  alias Ravner.Domains.DomainMetadata
  alias Ravner.Repo

  @base_lifecycle_states [:priority, :active, :redirect_internal, :redirect_external]
  @all_lifecycle_states [
    :priority,
    :active,
    :under_review,
    :placeholder,
    :redirect_internal,
    :redirect_external,
    :deprecated,
    :decommissioned,
    :abandoned
  ]

  @doc """
  Returns aggregate dashboard statistics with business insights.
  """
  @spec get(keyword()) :: map()
  def get(opts \\ []) do
    lifecycle_states = Keyword.get(opts, :lifecycle_states)
    aggregate_states = lifecycle_states || @all_lifecycle_states
    domain_ids = Keyword.get(opts, :domain_ids)

    # One query replaces the previous five (total / total_apex /
    # total_subdomains / lifecycle_apex / lifecycle_sub) by grouping on
    # (type, lifecycle_state) and partitioning the result in memory.
    %{
      total: total,
      total_apex: total_apex,
      total_subdomains: total_subdomains,
      lifecycle_apex: lifecycle_apex,
      lifecycle_sub: lifecycle_sub
    } = get_domain_totals_and_lifecycle(aggregate_states, domain_ids)

    now = DateTime.utc_now()
    week_ago = DateTime.add(now, -7 * 24 * 60 * 60, :second)
    month_ago = DateTime.add(now, -30 * 24 * 60 * 60, :second)

    http_stats = get_http_stats(total_apex, aggregate_states, domain_ids)

    # 2. SSL Analytics
    ssl_stats = get_ssl_stats(now, lifecycle_states, domain_ids)
    {ssl_alerts, domain_alerts} = get_expiry_alerts(now, lifecycle_states, domain_ids)

    # 3. Domain Registration Analytics
    domain_stats = get_domain_stats(now, aggregate_states, domain_ids)
    # 4. Infrastructure & Hosting
    infra_stats = get_infra_stats(aggregate_states, domain_ids)

    # 5. Governance & Risk (Ownership Gaps)
    governance = get_governance_stats(aggregate_states, domain_ids)

    # 6. Inventory & Trends
    top_by_subs = get_top_domains_by_subdomains(aggregate_states, domain_ids)

    scan_stats =
      get_scan_freshness_stats(total, week_ago, month_ago, aggregate_states, domain_ids)

    %{
      total: total,
      total_apex: total_apex,
      total_subdomains: total_subdomains,
      lifecycle_list: build_lifecycle_list(lifecycle_apex, lifecycle_sub),
      top_by_subs: top_by_subs,
      ssl_alerts: ssl_alerts,
      ssl: ssl_stats,
      domain_alerts: domain_alerts,
      domain: domain_stats,
      http: http_stats,
      infra: infra_stats,
      governance: governance,
      scan: scan_stats
    }
  end

  @doc "Returns lifecycle states included in the dashboard portfolio scope."
  @spec lifecycle_states(boolean()) :: [atom()]
  def lifecycle_states(include_under_review? \\ false) do
    if include_under_review?,
      do: @base_lifecycle_states ++ [:under_review],
      else: @base_lifecycle_states
  end

  @doc "Returns only dashboard lifecycle states eligible for security scanning."
  @spec scannable_lifecycle_states(boolean()) :: [atom()]
  def scannable_lifecycle_states(include_under_review? \\ false) do
    lifecycle_states(include_under_review?)
    |> Enum.filter(&(&1 in [:priority, :active, :under_review]))
  end

  # --- Data Fetching Helpers ---

  # Single query that returns one row per (type, lifecycle_state) pair
  # with its count, then aggregates everything in memory:
  #   - total                    -> sum of all counts
  #   - total_apex / _subdomains -> sums filtered by type
  #   - lifecycle_apex / _sub    -> %{lifecycle => count} maps
  defp get_domain_totals_and_lifecycle(lifecycle_states, domain_ids) do
    rows =
      Domain
      |> where([d], d.lifecycle_state in ^lifecycle_states)
      |> maybe_filter_domain_ids(domain_ids)
      |> group_by([d], [d.type, d.lifecycle_state])
      |> select([d], {d.type, d.lifecycle_state, count(d.id)})
      |> Repo.all()

    Enum.reduce(
      rows,
      %{
        total: 0,
        total_apex: 0,
        total_subdomains: 0,
        lifecycle_apex: %{},
        lifecycle_sub: %{}
      },
      fn {type, lifecycle, count}, acc ->
        acc = %{acc | total: acc.total + count}

        case type do
          :domain ->
            %{
              acc
              | total_apex: acc.total_apex + count,
                lifecycle_apex: Map.put(acc.lifecycle_apex, lifecycle, count)
            }

          :subdomain ->
            %{
              acc
              | total_subdomains: acc.total_subdomains + count,
                lifecycle_sub: Map.put(acc.lifecycle_sub, lifecycle, count)
            }

          _ ->
            acc
        end
      end
    )
  end

  defp get_http_stats(total_apex, lifecycle_states, domain_ids) do
    # Compute the buckets entirely in SQL. The "external redirect" decision
    # is the same logic as `external_redirect_dashboard?/2` but expressed
    # against the lower-cased host extracted from `final_url`:
    #
    #   * 4xx/5xx or status 0       -> :http_4xx_5xx
    #   * final-url host (sans "www.") differs from domain name (sans "www.")
    #                               -> :http_3xx
    #   * 2xx (and final-url empty or matching own host)
    #                               -> :http_200
    #   * anything else             -> uncounted (e.g. 1xx)
    #
    # The fragments embed host normalisation inline because Ecto fragments
    # can't be composed via `dynamic/2` inside `select`. The expression:
    #
    #   regexp_replace(split_part(regexp_replace(coalesce(final_url, ''),
    #     '^http(s|)://', ''), '/', 1), '^www\.', '')
    #
    # extracts the host from a URL like "https://www.example.com/path"
    # (-> "example.com") and reduces NULL/missing final_url to ''.
    #
    # NOTE: `^http(s|)://` is used instead of `^https?://` because Ecto's
    # `fragment/2` interprets every `?` in the SQL string as a positional
    # placeholder and would miscount the arguments otherwise.
    %{ok: ok, redirect: redirect, error: error, scanned: scanned} =
      from(d in Domain,
        join: m in DomainMetadata,
        on: m.domain_id == d.id,
        where: d.type == :domain and d.lifecycle_state in ^lifecycle_states,
        select: %{
          ok:
            sum(
              fragment(
                """
                CASE
                  WHEN ? >= 200 AND ? < 300
                   AND (
                     regexp_replace(split_part(regexp_replace(coalesce(?, ''), '^http(s|)://', ''), '/', 1), '^www\\.', '') = ''
                     OR regexp_replace(split_part(regexp_replace(coalesce(?, ''), '^http(s|)://', ''), '/', 1), '^www\\.', '')
                        = regexp_replace(?, '^www\\.', '')
                   )
                  THEN 1 ELSE 0
                END
                """,
                m.http_status,
                m.http_status,
                m.final_url,
                m.final_url,
                d.name
              )
            ),
          redirect:
            sum(
              fragment(
                """
                CASE
                  WHEN ? < 400 AND ? <> 0
                   AND regexp_replace(split_part(regexp_replace(coalesce(?, ''), '^http(s|)://', ''), '/', 1), '^www\\.', '') <> ''
                   AND regexp_replace(split_part(regexp_replace(coalesce(?, ''), '^http(s|)://', ''), '/', 1), '^www\\.', '')
                       <> regexp_replace(?, '^www\\.', '')
                  THEN 1 ELSE 0
                END
                """,
                m.http_status,
                m.http_status,
                m.final_url,
                m.final_url,
                d.name
              )
            ),
          error:
            sum(
              fragment(
                "CASE WHEN ? >= 400 OR ? = 0 THEN 1 ELSE 0 END",
                m.http_status,
                m.http_status
              )
            ),
          scanned: count(m.id)
        }
      )
      |> maybe_filter_first_domain_ids(domain_ids)
      |> Repo.one()
      |> normalize_http_stats()

    %{
      http_200: ok,
      http_3xx: redirect,
      http_4xx_5xx: error,
      http_unscanned: max(0, total_apex - scanned)
    }
  end

  defp normalize_http_stats(nil), do: %{ok: 0, redirect: 0, error: 0, scanned: 0}

  defp normalize_http_stats(row) do
    %{
      ok: row.ok || 0,
      redirect: row.redirect || 0,
      error: row.error || 0,
      scanned: row.scanned || 0
    }
  end

  defp get_ssl_stats(now, lifecycle_states, domain_ids) do
    # Expiration Buckets — scoped to operational Primary domains (Apex, www.*, or :priority)
    # so deprecated/abandoned domains and noisy technical subdomains (mx.*, mail.*) do not pollute KPIs.
    exp_7d = DateTime.add(now, 7 * 24 * 60 * 60, :second)
    exp_14d = DateTime.add(now, 14 * 24 * 60 * 60, :second)
    exp_30d = DateTime.add(now, 30 * 24 * 60 * 60, :second)
    lifecycle_states = lifecycle_states || Domain.operational_states()

    counts =
      from(m in DomainMetadata,
        join: d in Domain,
        on: m.domain_id == d.id,
        where: d.lifecycle_state in ^lifecycle_states,
        where:
          is_nil(d.parent_domain_id) or ilike(d.name, "www.%") or d.lifecycle_state == :priority,
        select: %{
          total: count(fragment("CASE WHEN ? IS NOT NULL THEN 1 END", m.ssl_valid_until)),
          expired: count(fragment("CASE WHEN ? < ? THEN 1 END", m.ssl_valid_until, ^now)),
          soon_7d:
            count(
              fragment(
                "CASE WHEN ? >= ? AND ? < ? THEN 1 END",
                m.ssl_valid_until,
                ^now,
                m.ssl_valid_until,
                ^exp_7d
              )
            ),
          soon_14d:
            count(
              fragment(
                "CASE WHEN ? >= ? AND ? < ? THEN 1 END",
                m.ssl_valid_until,
                ^now,
                m.ssl_valid_until,
                ^exp_14d
              )
            ),
          soon_30d:
            count(
              fragment(
                "CASE WHEN ? >= ? AND ? < ? THEN 1 END",
                m.ssl_valid_until,
                ^exp_7d,
                m.ssl_valid_until,
                ^exp_30d
              )
            )
        }
      )
      |> maybe_filter_joined_domain_ids(domain_ids)
      |> Repo.one() ||
        %{total: 0, expired: 0, soon_7d: 0, soon_14d: 0, soon_30d: 0}

    # Issuer Distribution — same operational Primary scope.
    issuers =
      from(m in DomainMetadata,
        join: d in Domain,
        on: m.domain_id == d.id,
        where: d.lifecycle_state in ^lifecycle_states,
        where:
          is_nil(d.parent_domain_id) or ilike(d.name, "www.%") or d.lifecycle_state == :priority,
        where: not is_nil(m.ssl_issuer),
        group_by: m.ssl_issuer,
        select: {m.ssl_issuer, count(m.id)},
        order_by: [desc: count(m.id)],
        limit: 5
      )
      |> maybe_filter_joined_domain_ids(domain_ids)
      |> Repo.all()
      |> Enum.map(fn {raw, count} -> {simplify_issuer(raw), count} end)

    Map.put(counts, :issuers, issuers)
  end

  defp get_infra_stats(lifecycle_states, domain_ids) do
    hosting =
      from(m in DomainMetadata,
        join: d in Domain,
        on: m.domain_id == d.id,
        where: d.lifecycle_state in ^lifecycle_states,
        where: not is_nil(m.hosting_platform),
        group_by: m.hosting_platform,
        select: {m.hosting_platform, count(m.id)},
        order_by: [desc: count(m.id)],
        limit: 5
      )
      |> maybe_filter_joined_domain_ids(domain_ids)
      |> Repo.all()

    registrars =
      from(m in DomainMetadata,
        join: d in Domain,
        on: m.domain_id == d.id,
        where: d.lifecycle_state in ^lifecycle_states,
        where: not is_nil(m.registrar),
        group_by: m.registrar,
        select: {m.registrar, count(m.id)},
        order_by: [desc: count(m.id)],
        limit: 5
      )
      |> maybe_filter_joined_domain_ids(domain_ids)
      |> Repo.all()

    %{
      hosting: hosting,
      registrars: registrars
    }
  end

  defp get_governance_stats(lifecycle_states, domain_ids) do
    # Single-pass aggregate: count rows missing each governance field.
    from(d in Domain,
      where: d.lifecycle_state in ^lifecycle_states,
      select: %{
        missing_pm:
          count(fragment("CASE WHEN ? IS NULL OR ? = '' THEN 1 END", d.pm_email, d.pm_email)),
        missing_po:
          count(fragment("CASE WHEN ? IS NULL OR ? = '' THEN 1 END", d.po_email, d.po_email)),
        missing_project: count(fragment("CASE WHEN ? IS NULL THEN 1 END", d.project_id)),
        missing_brand: count(fragment("CASE WHEN ? IS NULL THEN 1 END", d.brand_id))
      }
    )
    |> maybe_filter_first_domain_ids(domain_ids)
    |> Repo.one() ||
      %{missing_pm: 0, missing_po: 0, missing_project: 0, missing_brand: 0}
  end

  defp get_top_domains_by_subdomains(lifecycle_states, domain_ids) do
    Domain
    |> where([d], d.type == :domain and d.lifecycle_state in ^lifecycle_states)
    |> maybe_filter_first_domain_ids(domain_ids)
    |> join(:left, [d], s in Domain,
      on: s.parent_domain_id == d.id and s.lifecycle_state in ^lifecycle_states
    )
    |> maybe_filter_subdomain_ids(domain_ids)
    |> group_by([d], d.id)
    |> select([d, s], %{name: d.name, count: count(s.id)})
    |> order_by([_d, s], desc: count(s.id))
    |> limit(10)
    |> Repo.all()
    |> Enum.map(&{&1.name, &1.count})
    |> Enum.filter(fn {_, c} -> c > 0 end)
  end

  defp get_scan_freshness_stats(total, week_ago, month_ago, lifecycle_states, domain_ids) do
    # Collapsed: 3 round-trips → 1 single-row aggregate.
    %{this_week: this_week, this_month: this_month, older: older} =
      from(m in DomainMetadata,
        join: d in Domain,
        on: m.domain_id == d.id,
        where: d.lifecycle_state in ^lifecycle_states,
        select: %{
          this_week: count(fragment("CASE WHEN ? >= ? THEN 1 END", m.scanned_at, ^week_ago)),
          this_month:
            count(
              fragment(
                "CASE WHEN ? >= ? AND ? < ? THEN 1 END",
                m.scanned_at,
                ^month_ago,
                m.scanned_at,
                ^week_ago
              )
            ),
          older: count(fragment("CASE WHEN ? < ? THEN 1 END", m.scanned_at, ^month_ago))
        }
      )
      |> maybe_filter_joined_domain_ids(domain_ids)
      |> Repo.one() ||
        %{this_week: 0, this_month: 0, older: 0}

    %{
      this_week: this_week,
      this_month: this_month,
      older: older,
      never: max(0, total - this_week - this_month - older)
    }
  end

  # --- Utility Helpers ---

  defp simplify_issuer(issuer) when is_binary(issuer) do
    cond do
      String.contains?(issuer, "Let's Encrypt") ->
        "Let's Encrypt"

      String.contains?(issuer, "DigiCert") ->
        "DigiCert"

      String.contains?(issuer, "Cloudflare") ->
        "Cloudflare"

      String.contains?(issuer, "Google") ->
        "Google"

      String.contains?(issuer, "Sectigo") ->
        "Sectigo"

      String.contains?(issuer, "Amazon") ->
        "Amazon"

      issuer |> String.split("O=") |> length() > 1 ->
        issuer |> String.split("O=") |> List.last() |> String.split(",") |> List.first()

      true ->
        issuer |> String.split(",") |> List.first() |> String.replace(~r/^[A-Z]+=/, "")
    end
  end

  defp simplify_issuer(_), do: "Unknown"

  defp build_lifecycle_list(apex_map, sub_map) do
    lifecycle_order = [
      :priority,
      :active,
      :placeholder,
      :under_review,
      :deprecated,
      :decommissioned,
      :abandoned
    ]

    labels = %{
      priority: "Priority",
      active: "Active",
      placeholder: "Placeholder",
      under_review: "Under review",
      deprecated: "Deprecated",
      decommissioned: "Decommissioned",
      abandoned: "Abandoned"
    }

    lifecycle_order
    |> Enum.map(fn state ->
      apex = Map.get(apex_map, state, 0)
      sub = Map.get(sub_map, state, 0)

      %{
        state: state,
        label: Map.get(labels, state, to_string(state)),
        apex: apex,
        sub: sub,
        total: apex + sub
      }
    end)
    |> Enum.filter(&(&1.total > 0))
  end

  defp get_expiry_alerts(now, lifecycle_states, domain_ids) do
    soon = DateTime.add(now, 14 * 24 * 60 * 60, :second)
    lifecycle_states = lifecycle_states || [:active, :priority]

    alerts =
      Repo.all(
        from(m in DomainMetadata,
          join: d in Domain,
          on: m.domain_id == d.id,
          where: d.lifecycle_state in ^lifecycle_states,
          where:
            (m.ssl_valid_until < ^soon and m.http_status == 200) or
              (not is_nil(m.expiration_date) and m.expiration_date < ^soon),
          select: %{
            id: d.id,
            name: d.name,
            valid_until: m.ssl_valid_until,
            ssl_days_remaining: m.ssl_days_remaining,
            expiration_date: m.expiration_date
          }
        )
        |> maybe_filter_joined_domain_ids(domain_ids)
      )

    ssl_alerts =
      alerts
      |> Enum.filter(
        &(not is_nil(&1.valid_until) and DateTime.compare(&1.valid_until, soon) == :lt)
      )
      |> Enum.sort_by(& &1.valid_until, DateTime)
      |> Enum.map(fn alert ->
        alert
        |> Map.take([:id, :name, :valid_until])
        |> Map.put(:days_remaining, alert.ssl_days_remaining)
        |> Map.put(:status, expiry_status(alert.valid_until, now))
      end)

    domain_alerts =
      alerts
      |> Enum.filter(& &1.expiration_date)
      |> Enum.sort_by(& &1.expiration_date, DateTime)
      |> Enum.map(fn alert ->
        days_remaining = DateTime.diff(alert.expiration_date, now, :day)

        alert
        |> Map.take([:id, :name, :expiration_date])
        |> Map.put(:days_remaining, days_remaining)
        |> Map.put(:status, expiry_status(alert.expiration_date, now))
      end)

    {ssl_alerts, domain_alerts}
  end

  defp expiry_status(date, now) do
    if DateTime.compare(date, now) == :lt, do: :expired, else: :expiring
  end

  defp get_domain_stats(now, lifecycle_states, domain_ids) do
    exp_7d = DateTime.add(now, 7 * 24 * 60 * 60, :second)
    exp_30d = DateTime.add(now, 30 * 24 * 60 * 60, :second)

    counts =
      from(m in DomainMetadata,
        join: d in Domain,
        on: m.domain_id == d.id,
        where: d.lifecycle_state in ^lifecycle_states,
        select: %{
          total: count(fragment("CASE WHEN ? IS NOT NULL THEN 1 END", m.expiration_date)),
          expired: count(fragment("CASE WHEN ? < ? THEN 1 END", m.expiration_date, ^now)),
          soon_7d:
            count(
              fragment(
                "CASE WHEN ? >= ? AND ? < ? THEN 1 END",
                m.expiration_date,
                ^now,
                m.expiration_date,
                ^exp_7d
              )
            ),
          soon_30d:
            count(
              fragment(
                "CASE WHEN ? >= ? AND ? < ? THEN 1 END",
                m.expiration_date,
                ^exp_7d,
                m.expiration_date,
                ^exp_30d
              )
            )
        }
      )
      |> maybe_filter_joined_domain_ids(domain_ids)
      |> Repo.one() ||
        %{total: 0, expired: 0, soon_7d: 0, soon_30d: 0}

    Map.put(counts, :issuers, [])
  end

  defp maybe_filter_domain_ids(query, nil), do: query
  defp maybe_filter_domain_ids(query, domain_ids), do: where(query, [d], d.id in ^domain_ids)

  defp maybe_filter_first_domain_ids(query, nil), do: query

  defp maybe_filter_first_domain_ids(query, domain_ids),
    do: where(query, [d, ...], d.id in ^domain_ids)

  defp maybe_filter_joined_domain_ids(query, nil), do: query

  defp maybe_filter_joined_domain_ids(query, domain_ids),
    do: where(query, [_metadata, d], d.id in ^domain_ids)

  defp maybe_filter_subdomain_ids(query, nil), do: query

  defp maybe_filter_subdomain_ids(query, domain_ids),
    do: where(query, [_domain, subdomain], is_nil(subdomain.id) or subdomain.id in ^domain_ids)
end
