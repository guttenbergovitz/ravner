defmodule Ravner.Domains.Query do
  @moduledoc """
  Sub-context for domain search, multi-facet filtering, pagination, CSV export,
  certificate/registration views, and dashboard pulse queries.

  Delegated from `Ravner.Domains`.
  """

  import Ecto.Query

  alias Ravner.Domains.{Domain, DomainMetadata}
  alias Ravner.Governance.AshRunner
  alias Ravner.Repo

  @page_size 25
  @domain_listing_preloads [
    :parent_domain,
    :domain_tags,
    :domain_metadata,
    :project,
    :brand,
    :organization,
    subdomains: [:domain_metadata]
  ]

  @spec ids_matching_filters(keyword()) :: [integer()]
  def ids_matching_filters(opts \\ []) do
    filtered_query(opts)
    |> select([d], d.id)
    |> Repo.all()
  end

  @spec get_facet_counts(keyword()) :: %{
          lifecycle: [{atom(), integer()}],
          technical_status: [{atom(), integer()}],
          brands: [{integer(), String.t(), integer()}],
          organizations: [{integer(), String.t(), integer()}],
          projects: [{integer(), String.t(), integer()}],
          technologies: [{String.t(), map()}]
        }
  def get_facet_counts(opts \\ []) do
    search = Keyword.get(opts, :search, "")
    ip = Keyword.get(opts, :ip, "")
    include_subdomains = Keyword.get(opts, :include_subdomains, false)

    base_query =
      Domain
      |> filter_by_type(include_subdomains)
      |> filter_by_search(search)
      |> filter_by_ip(ip)
      |> filter_by_scope(Keyword.get(opts, :scope))

    %{
      lifecycle: get_lifecycle_facets(base_query, opts),
      technical_status: get_technical_status_facets(base_query, opts),
      brands: get_brand_facets(base_query, opts),
      organizations: get_organization_facets(base_query, opts),
      projects: get_project_facets(base_query, opts),
      technologies: get_technology_facets(base_query, opts)
    }
  end

  @spec list_domains_filtered(keyword()) :: %{
          domains: [Domain.t()],
          page: integer(),
          total_pages: integer(),
          total: integer(),
          page_size: integer()
        }
  def list_domains_filtered(opts \\ []) do
    base = filtered_query(opts)
    page = max(Keyword.get(opts, :page, 1), 1)

    total = Repo.aggregate(base, :count, :id)
    total_pages = max(ceil(total / @page_size), 1)
    page = min(page, total_pages)
    offset = (page - 1) * @page_size

    domains =
      base
      |> order_by([d], asc: d.name)
      |> limit(@page_size)
      |> offset(^offset)
      |> Repo.all()
      |> Ash.load!(@domain_listing_preloads, AshRunner.auth_opts())

    %{
      domains: domains,
      page: page,
      total_pages: total_pages,
      total: total,
      page_size: @page_size
    }
  end

  @spec list_domains_filtered_all(keyword()) :: [Domain.t()]
  def list_domains_filtered_all(opts \\ []) do
    filtered_query(opts)
    |> order_by([d], asc: d.name)
    |> Repo.all()
    |> Ash.load!(@domain_listing_preloads, AshRunner.auth_opts())
  end

  @spec suggest_domains(String.t() | term(), integer() | keyword(), keyword()) :: [String.t()]
  def suggest_domains(query, limit_or_opts \\ 5, opts \\ [])

  def suggest_domains(query, limit, opts) when is_integer(limit) do
    do_suggest_domains(query, limit, opts)
  end

  def suggest_domains(query, opts, _) when is_list(opts) do
    limit = Keyword.get(opts, :limit, 5)
    do_suggest_domains(query, limit, opts)
  end

  @spec filter_by_scope(Ecto.Queryable.t(), term()) :: Ecto.Queryable.t()
  def filter_by_scope(query, nil), do: query
  def filter_by_scope(query, %Ravner.Accounts.Scope{global?: true}), do: query

  def filter_by_scope(query, %Ravner.Accounts.Scope{domain_ids: domain_ids}) do
    where(query, [d], d.id in ^domain_ids)
  end

  def filter_by_scope(query, %Ravner.Accounts.User{} = user) do
    filter_by_scope(query, Ravner.Accounts.Scope.for_user(user))
  end

  @spec to_csv([Domain.t()]) :: String.t()
  def to_csv(domains) when is_list(domains) do
    header =
      "Name,Type,Lifecycle,Technical Status,HTTP Status,Final URL,IP v4,Tech Stack,Registrar,Expires,Scanned,Subdomains\n"

    rows = Enum.map_join(domains, "\n", &domain_to_csv_row/1)

    header <> rows <> "\n"
  end

  @spec list_ssl_certificates([atom()]) :: [map()]
  def list_ssl_certificates(states) when is_list(states) do
    from(m in DomainMetadata,
      join: d in Domain,
      on: m.domain_id == d.id,
      where: d.lifecycle_state in ^states,
      where: not is_nil(m.ssl_valid_until),
      order_by: [asc: m.ssl_valid_until],
      select: %{
        id: d.id,
        name: d.name,
        parent_domain_id: d.parent_domain_id,
        lifecycle_state: d.lifecycle_state,
        issuer: m.ssl_issuer,
        valid_from: m.ssl_valid_from,
        valid_until: m.ssl_valid_until,
        days_remaining: m.ssl_days_remaining
      }
    )
    |> Repo.all()
  end

  @spec list_domain_registrations([atom()]) :: [map()]
  def list_domain_registrations(states) when is_list(states) do
    from(m in DomainMetadata,
      join: d in Domain,
      on: m.domain_id == d.id,
      where: d.lifecycle_state in ^states,
      where: not is_nil(m.expiration_date),
      order_by: [asc: m.expiration_date],
      select: %{
        id: d.id,
        name: d.name,
        lifecycle_state: d.lifecycle_state,
        registrar: m.registrar,
        registration_date: m.registration_date,
        expiration_date: m.expiration_date
      }
    )
    |> Repo.all()
  end

  @spec landing_pulse_counts([atom()], keyword()) :: %{
          a11y_scanned: non_neg_integer(),
          a11y_compliant: non_neg_integer(),
          security_findings: non_neg_integer()
        }
  def landing_pulse_counts(
        lifecycle_states \\ [:priority, :active, :redirect_internal, :redirect_external],
        opts \\ []
      ) do
    domain_ids = Keyword.get(opts, :domain_ids)

    a11y_scanned =
      from(s in "a11y_scans",
        join: d in Domain,
        on: d.id == s.domain_id,
        where: d.lifecycle_state in ^lifecycle_states,
        where: s.status == "completed",
        select: count(fragment("DISTINCT ?", s.domain_id))
      )
      |> maybe_filter_pulse_domain_ids(domain_ids)
      |> Repo.one() || 0

    a11y_compliant =
      from(s in "a11y_scans",
        join: d in Domain,
        on: d.id == s.domain_id,
        where: d.lifecycle_state in ^lifecycle_states,
        where: s.status == "completed" and s.violations_count == 0,
        select: count(fragment("DISTINCT ?", s.domain_id))
      )
      |> maybe_filter_pulse_domain_ids(domain_ids)
      |> Repo.one() || 0

    security_findings =
      from(s in "security_scans",
        join: d in Domain,
        on: d.id == s.domain_id,
        join: f in "scan_findings",
        on: f.security_scan_id == s.id,
        where: d.lifecycle_state in ^lifecycle_states,
        where: s.status == "completed",
        where: f.severity in ["critical", "high"],
        select: count(f.id)
      )
      |> maybe_filter_pulse_security_domain_ids(domain_ids)
      |> Repo.one() || 0

    %{
      a11y_scanned: a11y_scanned,
      a11y_compliant: a11y_compliant,
      security_findings: security_findings
    }
  end

  defp maybe_filter_pulse_domain_ids(query, nil), do: query

  defp maybe_filter_pulse_domain_ids(query, ids),
    do: where(query, [_scan, domain], domain.id in ^ids)

  defp maybe_filter_pulse_security_domain_ids(query, nil), do: query

  defp maybe_filter_pulse_security_domain_ids(query, ids),
    do: where(query, [_scan, domain, _finding], domain.id in ^ids)

  # ── Facets ──────────────────────────────────────────────────────────────────

  defp get_lifecycle_facets(query, opts) do
    query
    |> filter_by_project(Keyword.get(opts, :project_id))
    |> filter_by_organization(Keyword.get(opts, :organization_id) || Keyword.get(opts, :org_id))
    |> filter_by_brand(Keyword.get(opts, :brand_id))
    |> group_by([d], d.lifecycle_state)
    |> select([d], {d.lifecycle_state, count(d.id)})
    |> Repo.all()
    |> Enum.reject(fn {k, _} -> is_nil(k) end)
    |> Enum.sort_by(fn {k, _} -> k end)
  end

  defp get_technical_status_facets(query, opts) do
    query
    |> filter_by_lifecycle(Keyword.get(opts, :lifecycle))
    |> filter_by_project(Keyword.get(opts, :project_id))
    |> filter_by_organization(Keyword.get(opts, :organization_id) || Keyword.get(opts, :org_id))
    |> filter_by_brand(Keyword.get(opts, :brand_id))
    |> group_by([d], d.technical_status)
    |> select([d], {d.technical_status, count(d.id)})
    |> Repo.all()
    |> Enum.reject(fn {k, _} -> is_nil(k) end)
    |> Enum.sort_by(fn {k, _} -> k end)
  end

  defp get_brand_facets(query, opts) do
    filtered_subquery =
      query
      |> filter_by_lifecycle(Keyword.get(opts, :lifecycle))
      |> filter_by_project(Keyword.get(opts, :project_id))
      |> filter_by_organization(Keyword.get(opts, :organization_id) || Keyword.get(opts, :org_id))

    from(b in Ravner.Inventory.Brand,
      left_join: d in subquery(filtered_subquery),
      on: d.brand_id == b.id,
      group_by: [b.id, b.display_name, b.name],
      select: {b.id, coalesce(b.display_name, b.name), count(d.id)}
    )
    |> Repo.all()
    |> Enum.sort_by(fn {_, name, _} -> name end)
  end

  defp get_organization_facets(query, opts) do
    filtered_subquery =
      query
      |> filter_by_lifecycle(Keyword.get(opts, :lifecycle))
      |> filter_by_project(Keyword.get(opts, :project_id))
      |> filter_by_brand(Keyword.get(opts, :brand_id))

    from(o in Ravner.Inventory.Organization,
      left_join: d in subquery(filtered_subquery),
      on: d.organization_id == o.id,
      group_by: [o.id, o.display_name, o.name],
      select: {o.id, coalesce(o.display_name, o.name), count(d.id)}
    )
    |> Repo.all()
    |> Enum.sort_by(fn {_, name, _} -> name end)
  end

  defp get_project_facets(query, opts) do
    filtered_subquery =
      query
      |> filter_by_lifecycle(Keyword.get(opts, :lifecycle))
      |> filter_by_organization(Keyword.get(opts, :organization_id) || Keyword.get(opts, :org_id))
      |> filter_by_brand(Keyword.get(opts, :brand_id))

    from(p in Ravner.Inventory.Project,
      left_join: d in subquery(filtered_subquery),
      on: d.project_id == p.id,
      group_by: [p.id, p.display_name, p.name],
      select: {p.id, coalesce(p.display_name, p.name), count(d.id)}
    )
    |> Repo.all()
    |> Enum.sort_by(fn {_, name, _} -> name end)
  end

  defp get_technology_facets(query, opts) do
    filtered_subquery =
      query
      |> filter_by_lifecycle(Keyword.get(opts, :lifecycle))
      |> filter_by_project(Keyword.get(opts, :project_id))
      |> filter_by_organization(Keyword.get(opts, :organization_id) || Keyword.get(opts, :org_id))
      |> filter_by_brand(Keyword.get(opts, :brand_id))

    raw_tech =
      from(m in DomainMetadata,
        join: d in subquery(filtered_subquery),
        on: d.id == m.domain_id,
        where: not is_nil(m.tech_stack) and m.tech_stack != [],
        select: %{tech_stack: m.tech_stack}
      )
      |> Repo.all()
      |> Enum.flat_map(& &1.tech_stack)
      |> Enum.flat_map(&split_comma_tech/1)
      |> Enum.reject(&junk_tech?/1)

    raw_tech
    |> Enum.map(&normalize_tech/1)
    |> Enum.group_by(fn {base, _ver, _orig} -> base end)
    |> Enum.map(fn {base, items} ->
      versions =
        items
        |> Enum.group_by(fn {_b, ver, _orig} -> ver end, fn {_b, _ver, orig} -> orig end)
        |> Enum.reject(fn {ver, _} -> is_nil(ver) end)
        |> Enum.map(fn {ver, origs} -> {ver, length(origs), hd(origs)} end)
        |> Enum.sort_by(fn {ver, _, _} -> parse_version_tuple(ver) end, :desc)

      total = length(items)
      originals = Enum.map(items, fn {_, _, orig} -> orig end) |> Enum.uniq()

      {base, %{total: total, versions: versions, originals: originals}}
    end)
    |> Enum.sort_by(fn {base, %{total: total}} -> {-total, String.downcase(base)} end)
  end

  defp split_comma_tech(name) do
    if String.contains?(name, ", ") and not String.contains?(name, "(") do
      String.split(name, ", ") |> Enum.map(&String.trim/1)
    else
      [name]
    end
  end

  defp junk_tech?(name) do
    String.length(name) > 60 or
      String.contains?(name, "Powered by") or
      String.contains?(name, "Page Builder") or
      String.contains?(name, "features:") or
      String.contains?(name, "GmbH") or
      String.contains?(name, "Inc.") or
      String.contains?(name, "Ltd.") or
      String.contains?(name, "Corp.") or
      String.contains?(name, "Site Kit by") or
      String.starts_with?(name, "e_") or
      String.starts_with?(name, "css_") or
      String.contains?(name, "_loading") or
      String.contains?(name, "-enabled") or
      String.contains?(name, "-auto") or
      String.contains?(name, "font_display")
  end

  defp normalize_tech(name) do
    cond do
      String.contains?(name, "/") and not String.contains?(name, "://") ->
        split_tech_delim(name, "/")

      Regex.match?(~r/^[\w.-]+:\d/, name) ->
        split_tech_delim(name, ":")

      true ->
        match_tech_regex_version(name)
    end
  end

  defp split_tech_delim(name, delim) do
    case String.split(name, delim, parts: 2) do
      [base, ver] -> {String.trim(base), String.trim(ver), name}
      _ -> {name, nil, name}
    end
  end

  defp match_tech_regex_version(name) do
    patterns = [~r/^(.+?) v([\d.]+)/, ~r/^(.+?) ([\d.]+) \(/, ~r/^(.+?) ([\d.]+)$/]

    Enum.find_value(patterns, {name, nil, name}, fn regex ->
      case Regex.run(regex, name) do
        [_, base, ver] -> {String.trim(base), ver, name}
        _ -> nil
      end
    end)
  end

  defp parse_version_tuple(nil), do: {0, 0, 0, 0}

  defp parse_version_tuple(ver) do
    ver
    |> String.split(".")
    |> Enum.take(4)
    |> Enum.map(fn s ->
      case Integer.parse(s) do
        {n, _} -> n
        :error -> 0
      end
    end)
    |> then(fn parts -> parts ++ List.duplicate(0, 4 - length(parts)) end)
    |> List.to_tuple()
  end

  # ── Filter Pipeline ─────────────────────────────────────────────────────────

  defp filtered_query(opts) do
    lifecycle_filter = Keyword.get(opts, :lifecycle, nil)
    show_archived = Keyword.get(opts, :show_archived, false)
    hide_placeholders = Keyword.get(opts, :hide_placeholders, false)

    Domain
    |> filter_by_type(Keyword.get(opts, :include_subdomains, false))
    |> filter_by_search(Keyword.get(opts, :search, ""))
    |> filter_by_lifecycle(lifecycle_filter)
    |> filter_exclude_archived(show_archived, lifecycle_filter)
    |> filter_exclude_placeholders(hide_placeholders, lifecycle_filter)
    |> filter_by_technical_status(Keyword.get(opts, :technical_status, nil))
    |> filter_by_ip(Keyword.get(opts, :ip, ""))
    |> filter_by_project(Keyword.get(opts, :project_id, nil))
    |> filter_by_organization(Keyword.get(opts, :organization_id) || Keyword.get(opts, :org_id))
    |> filter_by_brand(Keyword.get(opts, :brand_id, nil))
    |> filter_by_monitored(Keyword.get(opts, :monitored_only, false))
    |> filter_by_technology(Keyword.get(opts, :technology))
    |> filter_by_quick(Keyword.get(opts, :quick))
    |> filter_by_scope(Keyword.get(opts, :scope))
  end

  @quick_views [:needs_attention, :ssl_expiring, :unreachable, :no_brand]

  @doc "Preset listing filters shown as quick views (`quick` option)."
  def quick_views, do: @quick_views

  @doc """
  Count per quick view under the other active filters. The `:quick` option is ignored here,
  so counts stay comparable while one view is selected.
  """
  def quick_view_counts(opts \\ []) do
    base_opts = Keyword.delete(opts, :quick)

    Map.new(@quick_views, fn view ->
      {view,
       base_opts |> Keyword.put(:quick, view) |> filtered_query() |> Repo.aggregate(:count, :id)}
    end)
  end

  defp filter_by_type(query, true), do: query
  defp filter_by_type(query, _), do: where(query, type: :domain)

  defp filter_by_search(query, search) when search in [nil, ""], do: query

  defp filter_by_search(query, search) do
    pattern = "%#{search}%"
    where(query, [d], ilike(d.name, ^pattern))
  end

  defp filter_by_lifecycle(query, lifecycle) when lifecycle in [nil, "", :all, []], do: query

  defp filter_by_lifecycle(query, lifecycle) when is_list(lifecycle),
    do: where(query, [d], d.lifecycle_state in ^lifecycle)

  defp filter_by_lifecycle(query, lifecycle),
    do: where(query, [d], d.lifecycle_state == ^lifecycle)

  defp filter_exclude_archived(query, true, _lifecycle_filter), do: query

  defp filter_exclude_archived(query, _show, lifecycle) when lifecycle not in [nil, "", :all, []],
    do: query

  defp filter_exclude_archived(query, _show, _lifecycle) do
    archived = Domain.archived_states()
    where(query, [d], d.lifecycle_state not in ^archived)
  end

  defp filter_exclude_placeholders(query, false, _lifecycle_filter), do: query

  defp filter_exclude_placeholders(query, _hide, lifecycle)
       when lifecycle not in [nil, "", :all, []],
       do: query

  defp filter_exclude_placeholders(query, _hide, _lifecycle) do
    where(query, [d], d.lifecycle_state != :placeholder)
  end

  defp filter_by_technical_status(query, technical_status)
       when technical_status in [nil, "", :all, []],
       do: query

  defp filter_by_technical_status(query, technical_status) when is_list(technical_status),
    do: where(query, [d], d.technical_status in ^technical_status)

  defp filter_by_technical_status(query, technical_status),
    do: where(query, [d], d.technical_status == ^technical_status)

  defp filter_by_quick(query, nil), do: query

  # ponytail: SSL signal is ssl_valid_until < now+14d on primary domains only
  # (apex, www.*, priority), same rule as the dashboard expiry KPI.
  defp filter_by_quick(query, :no_brand), do: where(query, [d], is_nil(d.brand_id))

  defp filter_by_quick(query, :unreachable) do
    error = :error
    where(query, [d], d.technical_status == ^error)
  end

  defp filter_by_quick(query, :ssl_expiring) do
    where(query, [d], d.id in subquery(ssl_expiring_ids()))
  end

  defp filter_by_quick(query, :needs_attention) do
    statuses = [:error, :insecure]
    where(query, [d], d.technical_status in ^statuses or d.id in subquery(ssl_expiring_ids()))
  end

  defp ssl_expiring_ids do
    soon = DateTime.add(DateTime.utc_now(), 14 * 24 * 60 * 60, :second)
    priority = :priority

    from(m in DomainMetadata,
      join: d in Domain,
      on: m.domain_id == d.id,
      where: m.ssl_valid_until < ^soon,
      where:
        is_nil(d.parent_domain_id) or ilike(d.name, "www.%") or d.lifecycle_state == ^priority,
      select: m.domain_id
    )
  end

  defp filter_by_ip(query, ip) when ip in [nil, ""], do: query

  defp filter_by_ip(query, ip) do
    trimmed_ip = String.trim(ip)

    if trimmed_ip == "" do
      query
    else
      pattern = "%#{trimmed_ip}%"

      where(
        query,
        [d],
        d.id in subquery(
          from(m in DomainMetadata,
            where:
              fragment(
                "EXISTS (SELECT 1 FROM unnest(?) AS ip WHERE ip ILIKE ?)",
                m.ip_v4,
                ^pattern
              ),
            select: m.domain_id
          )
        )
      )
    end
  end

  defp filter_by_project(query, nil), do: query
  defp filter_by_project(query, []), do: query

  defp filter_by_project(query, project_id) when is_list(project_id),
    do: where(query, [d], d.project_id in ^project_id)

  defp filter_by_project(query, project_id), do: where(query, [d], d.project_id == ^project_id)

  defp filter_by_organization(query, org_id) when org_id in [nil, "", []], do: query

  defp filter_by_organization(query, org_id) do
    ids = List.wrap(org_id)

    where(
      query,
      [d],
      d.organization_id in ^ids or
        d.project_id in subquery(
          from(p in Ravner.Inventory.Project,
            where: p.organization_id in ^ids,
            select: p.id
          )
        )
    )
  end

  defp filter_by_brand(query, brand_id) when brand_id in [nil, "", []], do: query

  defp filter_by_brand(query, brand_id) do
    ids = List.wrap(brand_id)
    where(query, [d], d.brand_id in ^ids)
  end

  defp filter_by_monitored(query, true) do
    where(
      query,
      [d],
      d.id in subquery(
        from(m in DomainMetadata,
          where: not is_nil(m.heartbeat_interval_minutes),
          select: m.domain_id
        )
      )
    )
  end

  defp filter_by_monitored(query, _), do: query

  defp filter_by_technology(query, tech) when tech in [nil, "", []], do: query

  defp filter_by_technology(query, technologies) do
    tech_list = List.wrap(technologies)

    patterns =
      Enum.flat_map(tech_list, fn t ->
        if base_tech?(t) do
          [t, "#{t}/%", "#{t} %", "#{t}:%"]
        else
          [t]
        end
      end)

    where(
      query,
      [d],
      d.id in subquery(
        from(m in DomainMetadata,
          where:
            fragment(
              "EXISTS (SELECT 1 FROM unnest(?) AS tech WHERE tech = ANY(?) OR tech LIKE ANY(?))",
              m.tech_stack,
              ^Enum.reject(patterns, &String.contains?(&1, "%")),
              ^Enum.filter(patterns, &String.contains?(&1, "%"))
            ),
          select: m.domain_id
        )
      )
    )
  end

  defp base_tech?(name) do
    not (String.contains?(name, "/") or
           String.contains?(name, ":") or
           Regex.match?(~r/ v?\d/, name))
  end

  defp do_suggest_domains(query, limit, opts) when is_binary(query) and byte_size(query) > 0 do
    pattern = "%#{query}%"
    include_subdomains = Keyword.get(opts, :include_subdomains, false)

    Domain
    |> then(fn q -> if include_subdomains, do: q, else: where(q, type: :domain) end)
    |> where([d], ilike(d.name, ^pattern))
    |> order_by([d], asc: d.name)
    |> limit(^limit)
    |> select([d], d.name)
    |> Repo.all()
  end

  defp do_suggest_domains(_query, _limit, _opts), do: []

  # ── CSV Export ──────────────────────────────────────────────────────────────

  defp domain_to_csv_row(domain) do
    m =
      case domain.domain_metadata do
        %DomainMetadata{} = meta -> meta
        _ -> %DomainMetadata{}
      end

    subdomains_count =
      case domain.subdomains do
        subs when is_list(subs) -> length(subs)
        _ -> 0
      end

    [
      domain.name,
      to_string(domain.type),
      to_string(domain.lifecycle_state),
      to_string(domain.technical_status || :unknown),
      format_http_status(m.http_status),
      m.final_url || "",
      format_list(m.ip_v4),
      format_list(m.tech_stack),
      m.registrar || "",
      format_date(m.expiration_date, "%Y-%m-%d"),
      format_date(m.scanned_at, "%Y-%m-%d %H:%M"),
      to_string(subdomains_count)
    ]
    |> Enum.map_join(",", &csv_escape/1)
  end

  defp format_list(nil), do: ""
  defp format_list(list) when is_list(list), do: Enum.join(list, "; ")

  defp format_date(nil, _format), do: ""
  defp format_date(date, format), do: Calendar.strftime(date, format)

  defp format_http_status(nil), do: ""
  defp format_http_status(status), do: to_string(status)

  defp csv_escape(nil), do: ""

  defp csv_escape(value) do
    str = to_string(value)

    if String.contains?(str, [",", "\"", "\n", "\r"]) do
      escaped = String.replace(str, "\"", "\"\"")
      "\"#{escaped}\""
    else
      str
    end
  end
end
