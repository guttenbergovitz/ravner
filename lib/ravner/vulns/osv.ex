defmodule Ravner.Vulns.Osv do
  @moduledoc """
  OSV.dev client: `POST /v1/querybatch` for `{ecosystem, name, version}` queries.

    * Requests are chunked (OSV accepts up to 1000 queries per call).
    * Pages with `next_page_token` are followed, one query at a time, up to
      `@max_pages` pages per query. A query that is still paged after that is
      reported in the result as `truncated`, not silently cut.
    * CVSS scores are computed from the vector (`Ravner.Vulns.Cvss`), not taken
      from OSV's text. Severity falls back to `database_specific.severity`.
    * Fixed versions are the `fixed` events of the affected ranges for the
      queried package only.

  The HTTP call is injectable through the `:post` option so parsing can be
  tested without the network.
  """

  alias Ravner.Scans.HttpRetry
  alias Ravner.Vulns.{Cvss, Finding}

  @url "https://api.osv.dev/v1/querybatch"
  @chunk 1000
  @max_pages 5

  # Our lockfile ecosystem names -> OSV ecosystem names.
  @ecosystems %{
    "npm" => "npm",
    "pypi" => "PyPI",
    "cargo" => "crates.io",
    "composer" => "Packagist",
    "go" => "Go",
    "maven" => "Maven",
    "hex" => "Hex"
  }

  @type query :: {String.t(), String.t(), String.t()}

  @doc "The OSV name for one of our lockfile ecosystem keys (`\"pypi\"` → `\"PyPI\"`)."
  @spec ecosystem_name(String.t()) :: String.t()
  def ecosystem_name(eco), do: Map.get(@ecosystems, eco, eco)

  @doc """
  Queries OSV for all `queries`. Returns `{:ok, %{query => [Finding]}, truncated}`
  where `truncated` lists queries whose paging was cut off, or `{:error, reason}`
  when a request fails.
  """
  @spec fetch([query()], keyword()) :: {:ok, map(), [query()]} | {:error, term()}
  def fetch(queries, opts \\ []) do
    post = Keyword.get(opts, :post, &default_post/1)

    queries
    |> Enum.chunk_every(@chunk)
    |> Enum.reduce_while({:ok, %{}, []}, fn chunk, {:ok, acc, trunc} ->
      case fetch_chunk(chunk, post) do
        {:ok, found, t} -> {:cont, {:ok, Map.merge(acc, found), trunc ++ t}}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp fetch_chunk(chunk, post) do
    do_fetch(Enum.map(chunk, &{&1, nil}), post, %{}, [], 1)
  end

  # `pending` is [{query, page_token | nil}].
  defp do_fetch([], _post, acc, trunc, _page), do: {:ok, acc, trunc}

  defp do_fetch(pending, post, acc, trunc, page) do
    body = %{queries: Enum.map(pending, fn {q, tok} -> query_body(q, tok) end)}

    case post.(body) do
      {:ok, %{"results" => results}}
      when is_list(results) and length(results) == length(pending) ->
        {acc, next} =
          pending
          |> Enum.zip(results)
          |> Enum.reduce({acc, []}, fn {{q, _}, result}, {acc, next} ->
            found = result |> Map.get("vulns", []) |> List.wrap() |> parse_vulns(q)
            acc = Map.update(acc, q, found, &(&1 ++ found))

            case result["next_page_token"] do
              tok when is_binary(tok) and tok != "" -> {acc, [{q, tok} | next]}
              _ -> {acc, next}
            end
          end)

        cond do
          next == [] ->
            {:ok, acc, trunc}

          page >= @max_pages ->
            {:ok, acc, trunc ++ Enum.map(next, &elem(&1, 0))}

          true ->
            do_fetch(Enum.reverse(next), post, acc, trunc, page + 1)
        end

      {:ok, other} ->
        {:error, {:osv_bad_response, other}}

      {:error, reason} ->
        {:error, {:osv_unavailable, reason}}
    end
  end

  defp query_body({eco, name, version}, nil) do
    %{"package" => %{"name" => name, "ecosystem" => osv_ecosystem(eco)}, "version" => version}
  end

  defp query_body(q, token), do: Map.put(query_body(q, nil), "page_token", token)

  defp osv_ecosystem(eco), do: Map.get(@ecosystems, eco, eco)

  @doc "Parses the `vulns` of one OSV result for the queried package."
  @spec parse_vulns([map()], query()) :: [Finding.t()]
  def parse_vulns(vulns, {eco, name, version}) do
    Enum.map(vulns, &parse_vuln(&1, {eco, name, version}))
  end

  @doc false
  def parse_vuln(v, {eco, name, version}) do
    id = v["id"]
    aliases = v |> Map.get("aliases", []) |> List.wrap()
    cve = Enum.find([id | aliases], &(is_binary(&1) and String.starts_with?(&1, "CVE-")))
    {score, vector} = cvss_v3(v)

    %Finding{
      id: id,
      cve: cve,
      aliases: aliases,
      ecosystem: eco,
      package: name,
      version: version,
      summary: summary(v),
      severity: severity(v, score),
      cvss_score: score,
      cvss_vector: vector,
      score_source: if(score, do: "osv"),
      fixed_versions: fixed_versions(v, eco, name),
      sources: ["osv"],
      references:
        v |> Map.get("references", []) |> Enum.map(& &1["url"]) |> Enum.reject(&is_nil/1)
    }
  end

  # The OSV schema allows `severity` on the vulnerability and on each affected entry.
  # Use the first CVSS v3 vector found at either level.
  defp cvss_v3(v) do
    affected_severities =
      v |> Map.get("affected", []) |> List.wrap() |> Enum.flat_map(&List.wrap(&1["severity"]))

    (List.wrap(Map.get(v, "severity", [])) ++ affected_severities)
    |> Enum.find(&(&1["type"] == "CVSS_V3"))
    |> case do
      %{"score" => vector} when is_binary(vector) ->
        case Cvss.score(vector) do
          {:ok, score, _band} -> {score, vector}
          {:error, _} -> {nil, vector}
        end

      _ ->
        {nil, nil}
    end
  end

  defp severity(_v, score) when is_number(score), do: band(score)
  defp severity(v, _score), do: database_severity(v)

  defp band(score) when score == 0, do: "none"
  defp band(score) when score < 4.0, do: "low"
  defp band(score) when score < 7.0, do: "medium"
  defp band(score) when score < 9.0, do: "high"
  defp band(_score), do: "critical"

  defp database_severity(v) do
    case get_in(v, ["database_specific", "severity"]) do
      s when is_binary(s) -> String.downcase(s)
      _ -> nil
    end
  end

  defp summary(v) do
    cond do
      is_binary(v["summary"]) and v["summary"] != "" ->
        v["summary"]

      is_binary(v["details"]) ->
        v["details"] |> String.split("\n", parts: 2) |> hd() |> String.slice(0, 280)

      true ->
        nil
    end
  end

  defp fixed_versions(v, eco, name) do
    osv_eco = osv_ecosystem(eco)

    v
    |> Map.get("affected", [])
    |> List.wrap()
    |> Enum.filter(fn aff ->
      aff["package"]["name"] == name and aff["package"]["ecosystem"] == osv_eco
    end)
    |> Enum.flat_map(fn aff ->
      for range <- List.wrap(aff["ranges"]),
          event <- List.wrap(range["events"]),
          fixed = event["fixed"],
          is_binary(fixed),
          do: fixed
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp default_post(body) do
    HttpRetry.with_retry(
      fn ->
        Req.post(url: @url, json: body, receive_timeout: 15_000, retry: false)
      end,
      max_retries: 2
    )
    |> case do
      {:ok, %Req.Response{status: 200, body: decoded}} -> {:ok, decoded}
      {:ok, %Req.Response{status: status}} -> {:error, {:http, status}}
      {:error, reason} -> {:error, reason}
    end
  end
end
