defmodule Ravner.Vulns.Epss do
  @moduledoc """
  FIRST EPSS client: `GET /data/v1/epss?cve=CVE-1,CVE-2,...`.

  EPSS is the estimated probability of exploitation in the next 30 days. A CVE
  with no EPSS row is `missing` (FIRST has no estimate for it). A batch that
  fails is `unavailable` for its CVEs. These are different states and both are
  kept, so scoring does not read a failed request as a low probability.

  Requests are chunked (100 ids per call). Values outside [0, 1] are rejected
  rather than clamped.
  """

  @url "https://api.first.org/data/v1/epss"
  @chunk 100

  @type score :: %{epss: float(), percentile: float(), date: String.t() | nil}
  @type result :: %{
          scores: %{String.t() => score()},
          unavailable: [String.t()],
          error: term() | nil
        }

  @doc "Scores for the CVE ids. Options: `:get` (`fn url -> {:ok, status, body} | {:error, r}`), `:url`."
  @spec fetch([String.t()], keyword()) :: result()
  def fetch(cve_ids, opts \\ []) do
    get = Keyword.get(opts, :get, &default_get/1)
    url = Keyword.get(opts, :url, @url)

    ids = cve_ids |> Enum.map(&String.upcase/1) |> Enum.uniq()

    ids
    |> Enum.chunk_every(@chunk)
    |> Enum.reduce(%{scores: %{}, unavailable: [], error: nil}, fn chunk, acc ->
      case fetch_chunk(chunk, url, get) do
        {:ok, scores} ->
          %{acc | scores: Map.merge(acc.scores, scores)}

        {:error, reason} ->
          %{acc | unavailable: acc.unavailable ++ chunk, error: acc.error || reason}
      end
    end)
  end

  @doc "State of one CVE in a fetch result: `{:ok, score}`, `:missing` or `:unavailable`."
  @spec state(result(), String.t() | nil) :: {:ok, score()} | :missing | :unavailable | :no_cve
  def state(_result, nil), do: :no_cve

  def state(%{scores: scores, unavailable: unavailable}, cve) do
    id = String.upcase(cve)

    cond do
      Map.has_key?(scores, id) -> {:ok, scores[id]}
      id in unavailable -> :unavailable
      true -> :missing
    end
  end

  defp fetch_chunk(chunk, url, get) do
    full = url <> "?" <> URI.encode_query(%{"cve" => Enum.join(chunk, ",")})

    case get.(full) do
      {:ok, 200, %{"data" => data}} when is_list(data) ->
        {:ok, parse_rows(data)}

      {:ok, 200, body} when is_binary(body) ->
        case Jason.decode(body) do
          {:ok, %{"data" => data}} when is_list(data) -> {:ok, parse_rows(data)}
          _ -> {:error, :invalid_response}
        end

      {:ok, status, _} ->
        {:error, {:http, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc false
  def parse_rows(rows) do
    for row <- rows, into: %{} do
      id = row |> Map.get("cve", "") |> String.upcase()
      {id, row}
    end
    |> Enum.flat_map(fn {id, row} ->
      with {:ok, epss} <- unit(row["epss"]),
           {:ok, pct} <- unit(row["percentile"]) do
        [{id, %{epss: epss, percentile: pct, date: row["date"]}}]
      else
        _ -> []
      end
    end)
    |> Map.new()
  end

  defp unit(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {f, ""} when f >= 0.0 and f <= 1.0 -> {:ok, f}
      _ -> :error
    end
  end

  defp unit(value) when is_number(value) and value >= 0 and value <= 1, do: {:ok, value / 1}
  defp unit(_), do: :error

  defp default_get(url) do
    case Req.get(url: url, receive_timeout: 20_000, retry: false) do
      {:ok, %Req.Response{status: status, body: body}} -> {:ok, status, body}
      {:error, reason} -> {:error, reason}
    end
  end
end
