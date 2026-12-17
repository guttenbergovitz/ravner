defmodule Ravner.Vulns.Ghsa do
  @moduledoc """
  GitHub Security Advisories client: `GET /advisories?ecosystem=E&affects=name@version`.

  GitHub filters server-side with `affects`, so every returned advisory already
  affects the queried version. Fixed versions are the `first_patched_version`
  of the matching package entry. The CVSS score is recomputed from the vector
  when one is given, so it is comparable with OSV's.

  A token (`GITHUB_TOKEN` or the `:token` option) raises the rate limit; without
  one the client stops with `:rate_limited` on 403/429 and returns what it got.
  """

  alias Ravner.Vulns.{Cvss, Finding}

  @url "https://api.github.com/advisories"

  # Our lockfile ecosystem names -> GitHub advisory ecosystem names.
  @ecosystems %{
    "npm" => "npm",
    "pypi" => "pip",
    "cargo" => "rust",
    "composer" => "composer",
    "go" => "go",
    "maven" => "maven"
  }

  @doc """
  Fetches advisories for `{ecosystem, name, version}` queries. Returns
  `{:ok, %{query => [Finding]}, failed}` or `{:ok, results, failed, :rate_limited}`.
  Options: `:get` (`fn url, headers -> {:ok, status, body} | {:error, reason}`),
  `:token`, `:sleep`.
  """
  def fetch(queries, opts \\ []) do
    get = Keyword.get(opts, :get, &default_get/2)
    token = Keyword.get(opts, :token, System.get_env("GITHUB_TOKEN"))
    headers = headers(token)

    do_fetch(queries, get, headers, %{}, [])
  end

  defp do_fetch([], _get, _headers, acc, failed), do: {:ok, acc, Enum.reverse(failed)}

  defp do_fetch([{eco, name, version} = q | rest] = queries, get, headers, acc, failed) do
    url = url(eco, name, version)

    case get.(url, headers) do
      {:ok, 200, list} when is_list(list) ->
        do_fetch(rest, get, headers, Map.put(acc, q, parse_list(list, q)), failed)

      {:ok, status, _} when status in [403, 429] ->
        {:ok, acc, Enum.reverse(failed) ++ queries, :rate_limited}

      _ ->
        do_fetch(rest, get, headers, acc, [q | failed])
    end
  end

  @doc "Parses an advisory list (GitHub response) for one queried package version."
  @spec parse_list([map()], {String.t(), String.t(), String.t()}) :: [Finding.t()]
  def parse_list(list, {eco, name, version}) do
    Enum.map(list, &parse_advisory(&1, {eco, name, version}))
  end

  @doc false
  def parse_advisory(adv, {eco, name, version}) do
    cve = adv["cve_id"]
    {score, vector} = score(adv["cvss"])

    %Finding{
      id: adv["ghsa_id"],
      cve: cve,
      aliases: Enum.reject([adv["ghsa_id"], cve], &is_nil/1),
      ecosystem: eco,
      package: name,
      version: version,
      summary: adv["summary"],
      severity: adv["severity"] && String.downcase(adv["severity"]),
      cvss_score: score,
      cvss_vector: vector,
      score_source: if(score, do: "ghsa"),
      fixed_versions: fixed_versions(adv, name),
      sources: ["ghsa"],
      references: Enum.reject([adv["html_url"]], &is_nil/1)
    }
  end

  defp score(%{"vector_string" => vector} = cvss) when is_binary(vector) do
    case Cvss.score(vector) do
      {:ok, computed, _} -> {computed, vector}
      {:error, _} -> {reported(cvss), vector}
    end
  end

  defp score(cvss) when is_map(cvss), do: {reported(cvss), nil}
  defp score(_), do: {nil, nil}

  defp reported(%{"score" => s}) when is_number(s), do: s
  defp reported(_), do: nil

  defp fixed_versions(adv, name) do
    adv
    |> Map.get("vulnerabilities", [])
    |> List.wrap()
    |> Enum.filter(&(get_in(&1, ["package", "name"]) == name))
    |> Enum.map(& &1["first_patched_version"])
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp url(eco, name, version) do
    gh_eco = Map.get(@ecosystems, eco, eco)

    query =
      URI.encode_query(%{
        "ecosystem" => gh_eco,
        "affects" => "#{name}@#{version}",
        "per_page" => 100
      })

    "#{@url}?#{query}"
  end

  defp headers(nil), do: [{"accept", "application/vnd.github+json"}]
  defp headers(""), do: headers(nil)

  defp headers(token),
    do: [{"accept", "application/vnd.github+json"}, {"authorization", "Bearer #{token}"}]

  defp default_get(url, headers) do
    case Req.get(url: url, headers: headers, receive_timeout: 20_000, retry: false) do
      {:ok, %Req.Response{status: status, body: body}} -> {:ok, status, body}
      {:error, reason} -> {:error, reason}
    end
  end
end
