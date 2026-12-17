defmodule Ravner.Vulns.Nvd do
  @moduledoc """
  NVD (NIST) CVE client, used to enrich CVE ids found by OSV or GHSA.

  NVD is keyed by CVE, not by package, so records are attached to package
  findings through `enrich/2`, never returned as package findings of their own.
  Scores are taken from NVD's `cvssMetricV31` (then `cvssMetricV30`) and checked
  against the vector with `Ravner.Vulns.Cvss`; a mismatch is kept as NVD's value
  with `score_source` "nvd" and reported as `:score_mismatch` in the record.

  Without an API key NVD allows about 5 requests per 30 seconds. `fetch/2`
  spaces requests accordingly and stops with `rate_limited` on 403/429, returning
  the ids it did get, so the caller can keep the rest unenriched and say so.
  """

  alias Ravner.Vulns.{Cvss, Finding}

  @url "https://services.nvd.nist.gov/rest/json/cves/2.0"
  @spacing_ms 6_500

  @doc """
  Fetches records for CVE ids. Returns `{:ok, records, missing}`, where `records`
  maps CVE id to record and `missing` lists ids with no record. On 403/429 it
  returns `{:ok, records, missing, :rate_limited}` with every id not yet fetched in
  `missing`.

  Options: `:get` (`fn url, headers -> {:ok, status, body} | {:error, reason}`),
  `:sleep` (`fn ms -> any`), `:api_key`.
  """
  @spec fetch([String.t()], keyword()) ::
          {:ok, map(), [String.t()]} | {:ok, map(), [String.t()], :rate_limited}
  def fetch(cve_ids, opts \\ []) do
    ctx = %{
      get: Keyword.get(opts, :get, &default_get/2),
      sleep: Keyword.get(opts, :sleep, &Process.sleep/1),
      headers: if(key = opts[:api_key], do: [{"apiKey", key}], else: [])
    }

    do_fetch(cve_ids, ctx, %{}, [], true)
  end

  defp do_fetch([], _ctx, acc, missing, _first?), do: {:ok, acc, Enum.reverse(missing)}

  defp do_fetch([id | rest] = ids, ctx, acc, missing, first?) do
    unless first?, do: ctx.sleep.(@spacing_ms)

    case ctx.get.("#{@url}?cveId=#{URI.encode_www_form(id)}", ctx.headers) do
      {:ok, 200, %{"vulnerabilities" => [%{"cve" => cve} | _]}} ->
        do_fetch(rest, ctx, Map.put(acc, id, record(cve)), missing, false)

      {:ok, status, _} when status in [403, 429] ->
        {:ok, acc, Enum.reverse(missing) ++ ids, :rate_limited}

      _ ->
        do_fetch(rest, ctx, acc, [id | missing], false)
    end
  end

  @doc "Parsed NVD CVE object into a record map."
  @spec record(map()) :: map()
  def record(cve) do
    {score, vector, severity} = cvss(cve)

    %{
      id: cve["id"],
      score: score,
      vector: vector,
      severity: severity,
      summary: english_description(cve),
      references:
        cve |> Map.get("references", []) |> Enum.map(& &1["url"]) |> Enum.reject(&is_nil/1),
      score_mismatch: mismatch?(score, vector)
    }
  end

  @doc """
  Attaches NVD records to findings that carry the same CVE. Findings without a
  matching record are returned unchanged.
  """
  @spec enrich([Finding.t()], map()) :: [Finding.t()]
  def enrich(findings, records) do
    Enum.flat_map(findings, fn f ->
      case f.cve && Map.get(records, f.cve) do
        %{score: score} = rec when not is_nil(score) ->
          nvd = %Finding{
            id: rec.id,
            cve: rec.id,
            sources: ["nvd"],
            summary: rec.summary,
            severity: rec.severity,
            cvss_score: score,
            cvss_vector: rec.vector,
            score_source: "nvd",
            references: rec.references
          }

          Finding.merge([f, nvd])

        _ ->
          [f]
      end
    end)
  end

  defp cvss(cve) do
    metrics = Map.get(cve, "metrics", %{})

    entry =
      Enum.find_value(["cvssMetricV31", "cvssMetricV30"], fn key ->
        metrics |> Map.get(key, []) |> List.first()
      end)

    case entry do
      %{"cvssData" => data} ->
        {data["baseScore"], data["vectorString"],
         data["baseSeverity"] && String.downcase(data["baseSeverity"])}

      _ ->
        {nil, nil, nil}
    end
  end

  defp mismatch?(score, vector) when is_number(score) and is_binary(vector) do
    case Cvss.score(vector) do
      {:ok, computed, _} -> abs(computed - score) > 0.05
      _ -> false
    end
  end

  defp mismatch?(_, _), do: false

  defp english_description(cve) do
    cve
    |> Map.get("descriptions", [])
    |> Enum.find_value(fn d -> if d["lang"] == "en", do: d["value"] end)
  end

  defp default_get(url, headers) do
    case Req.get(url: url, headers: headers, receive_timeout: 20_000, retry: false) do
      {:ok, %Req.Response{status: status, body: body}} -> {:ok, status, body}
      {:error, reason} -> {:error, reason}
    end
  end
end
