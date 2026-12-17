defmodule Ravner.Vulns.Kev do
  @moduledoc """
  CISA Known Exploited Vulnerabilities catalogue.

  `fetch/1` downloads the catalogue once; `status/2` answers per CVE with one of
  three values, and the difference matters:

    * `{:listed, entry}`: the CVE is in the catalogue (entry has the due date,
      ransomware flag and vendor/product).
    * `:not_listed`: the catalogue was read and the CVE is not in it.
    * `:unknown`: no catalogue could be read. This is not the same as
      `:not_listed`; scoring must treat it as missing data.

  atnp keeps the catalogue per client instance and returns "not in KEV" when
  the download fails. This module does not do that.
  """

  @url "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json"

  defstruct version: nil, released: nil, entries: %{}

  @type entry :: %{
          date_added: String.t() | nil,
          due_date: String.t() | nil,
          ransomware: boolean(),
          vendor: String.t() | nil,
          product: String.t() | nil,
          name: String.t() | nil,
          required_action: String.t() | nil
        }
  @type t :: %__MODULE__{
          version: String.t() | nil,
          released: String.t() | nil,
          entries: %{String.t() => entry()}
        }

  @doc "Downloads and parses the catalogue. Options: `:get` (`fn url -> {:ok, status, body} | {:error, r}`), `:url`."
  @spec fetch(keyword()) :: {:ok, t()} | {:error, term()}
  def fetch(opts \\ []) do
    with {:ok, raw} <- fetch_raw(opts), do: parse(raw)
  end

  @doc "Downloads the decoded catalogue JSON, without parsing it. Same options as `fetch/1`."
  @spec fetch_raw(keyword()) :: {:ok, map()} | {:error, term()}
  def fetch_raw(opts \\ []) do
    get = Keyword.get(opts, :get, &default_get/1)
    url = Keyword.get(opts, :url, @url)

    case get.(url) do
      {:ok, 200, body} when is_binary(body) ->
        case Jason.decode(body) do
          {:ok, %{} = map} -> {:ok, map}
          _ -> {:error, :invalid_catalogue}
        end

      {:ok, 200, %{} = map} ->
        {:ok, map}

      {:ok, status, _} ->
        {:error, {:http, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc "Parses the catalogue JSON (already decoded map, or a binary)."
  @spec parse(map() | binary()) :: {:ok, t()} | {:error, :invalid_catalogue}
  def parse(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, map} -> parse(map)
      _ -> {:error, :invalid_catalogue}
    end
  end

  def parse(%{"vulnerabilities" => vulns} = map) when is_list(vulns) do
    entries =
      for v <- vulns, is_binary(v["cveID"]), into: %{} do
        {String.upcase(v["cveID"]), entry(v)}
      end

    {:ok,
     %__MODULE__{version: map["catalogVersion"], released: map["dateReleased"], entries: entries}}
  end

  def parse(_), do: {:error, :invalid_catalogue}

  @doc "Status of one CVE against a catalogue (or `:unknown` when there is none)."
  @spec status({:ok, t()} | {:error, term()} | t(), String.t() | nil) ::
          {:listed, entry()} | :not_listed | :unknown
  def status({:ok, %__MODULE__{} = cat}, cve), do: status(cat, cve)
  def status({:error, _}, _cve), do: :unknown
  def status(_, nil), do: :unknown

  def status(%__MODULE__{entries: entries}, cve) do
    case Map.fetch(entries, String.upcase(cve)) do
      {:ok, entry} -> {:listed, entry}
      :error -> :not_listed
    end
  end

  defp entry(v) do
    %{
      date_added: v["dateAdded"],
      due_date: v["dueDate"],
      ransomware: v["knownRansomwareCampaignUse"] == "Known",
      vendor: v["vendorProject"],
      product: v["product"],
      name: v["vulnerabilityName"],
      required_action: v["requiredAction"]
    }
  end

  defp default_get(url) do
    case Req.get(url: url, receive_timeout: 30_000, retry: false) do
      {:ok, %Req.Response{status: status, body: body}} -> {:ok, status, body}
      {:error, reason} -> {:error, reason}
    end
  end
end
