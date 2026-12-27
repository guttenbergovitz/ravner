defmodule Ravner.Inventory.DiscoveryClues do
  @moduledoc """
  Finds domains that probably belong to the same application, from data the scans already
  stored. A clue is a reason to ask, never a fact.

  Strong clues: the `www` twin, a redirect, CNAME or certificate that names another of our
  domains, and the same built script file. A shared server address is weak, because hosting
  companies put strangers on one address; it counts only when few domains share it.
  """

  import Ecto.Query

  alias Ravner.Domains.{DnsRecord, Domain, DomainMetadata, Query}
  alias Ravner.Repo

  # More sharers than this means common hosting or a common library, not one application.
  @max_ip_sharers 3
  @max_script_sharers 10

  @type match :: %{
          domain_id: integer(),
          name: String.t(),
          strong?: boolean(),
          reasons: [String.t()]
        }

  @doc """
  Related domains by domain id, strong matches first. `:scope` limits both sides, so nobody
  learns about a domain they may not see.
  """
  # ponytail: reads the clues of every visible domain; store them if portfolios reach tens
  # of thousands of domains.
  @spec related(keyword()) :: %{integer() => [match()]}
  def related(opts \\ []) do
    domains = load(Keyword.get(opts, :scope))
    names = Map.new(domains, &{&1.id, &1.name})

    domains
    |> Enum.flat_map(fn d -> Enum.map(clues(d), &{&1.key, Map.put(&1, :id, d.id)}) end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.flat_map(&pairs/1)
    |> Enum.group_by(&{&1.from, &1.to})
    |> Enum.map(fn {{from, to}, found} ->
      {from,
       %{
         domain_id: to,
         name: names[to],
         strong?: Enum.any?(found, & &1.strong?),
         reasons: found |> Enum.map(& &1.reason) |> Enum.uniq() |> Enum.sort()
       }}
    end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.new(fn {id, found} -> {id, Enum.sort_by(found, &{not &1.strong?, &1.name})} end)
  end

  defp load(scope) do
    cnames =
      from(r in DnsRecord, where: ilike(r.type, "cname"), select: {r.domain_id, r.value})
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    Domain
    |> Query.filter_by_scope(scope)
    |> join(:left, [d], m in DomainMetadata, on: m.domain_id == d.id)
    |> select([d, m], %{
      id: d.id,
      name: d.name,
      target: d.redirect_target_url,
      final_url: m.final_url,
      subject: m.ssl_subject,
      ips: m.ip_v4,
      scripts: m.js_assets
    })
    |> Repo.all()
    |> Enum.map(&Map.put(&1, :cnames, Map.get(cnames, &1.id, [])))
  end

  # A domain "is" its own host name. Pointing at a host gives the same key with a reason.
  defp clues(d) do
    own = String.downcase(d.name)

    pointers =
      [
        {"redirect", url_host(d.target)},
        {"redirect", url_host(d.final_url)}
      ] ++
        Enum.map(d.cnames, &{"DNS alias (CNAME)", host(&1)}) ++
        Enum.map(host_names(d.subject), &{"shared certificate", &1})

    [%{key: {:host, own}, reason: nil}, %{key: {:twin, bare(own)}, reason: "www address"}] ++
      for({reason, h} <- pointers, h not in [nil, own], do: %{key: {:host, h}, reason: reason}) ++
      for(s <- d.scripts || [], f = built_file(s), uniq: true, do: script(f)) ++
      for(ip <- d.ips || [], uniq: true, do: %{key: {:ip, ip}, reason: "same server address"})
  end

  defp script(file), do: %{key: {:script, file}, reason: "same script file"}

  defp pairs({{:host, _}, entries}) do
    selves = Enum.filter(entries, &is_nil(&1.reason))

    for(
      self <- selves,
      e <- entries,
      e.reason != nil,
      e.id != self.id,
      do: both(self.id, e.id, e.reason, true)
    )
    |> List.flatten()
  end

  defp pairs({{kind, _}, entries}) do
    if length(entries) <= limit(kind) do
      for a <- entries, b <- entries, a.id != b.id do
        %{from: a.id, to: b.id, reason: a.reason, strong?: kind != :ip}
      end
    else
      []
    end
  end

  defp both(a, b, reason, strong?) do
    [
      %{from: a, to: b, reason: reason, strong?: strong?},
      %{from: b, to: a, reason: reason, strong?: strong?}
    ]
  end

  defp limit(:ip), do: @max_ip_sharers
  defp limit(:script), do: @max_script_sharers
  defp limit(:twin), do: 2

  # Only names with a content hash, such as app-3f9a1c2b.js: "jquery.min.js" is everywhere.
  defp built_file(url) do
    file = url |> to_string() |> String.split(["?", "#"]) |> hd() |> Path.basename()
    if file =~ ~r/[-._](?=[a-z]*\d)[0-9a-z]{8,}(\.min|\.chunk|\.bundle)?\.m?js$/i, do: file
  end

  defp url_host(nil), do: nil

  defp url_host(url) do
    case URI.new(url) do
      {:ok, %{host: h}} when is_binary(h) -> host(h)
      _ -> nil
    end
  end

  defp host(value), do: value |> String.downcase() |> String.trim() |> String.trim_trailing(".")

  # "CN=shop.example.com, O=..." A wildcard names no single domain.
  defp host_names(nil), do: []

  defp host_names(subject) do
    ~r/(?<![\w.*-])[a-z0-9-]+(\.[a-z0-9-]+)+/i
    |> Regex.scan(subject, capture: :first)
    |> Enum.map(fn [h] -> String.downcase(h) end)
  end

  defp bare("www." <> rest), do: rest
  defp bare(name), do: name
end
