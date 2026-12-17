defmodule Ravner.Scans.LicenseRegistry do
  @moduledoc """
  Looks up npm package licences in the public registry, for packages whose lockfile
  does not record one.

  Off by default (`:ravner, :npm_license_registry`). When on, each lookup sends the
  package name and version to registry.npmjs.org, the same kind of data already sent
  to OSV. Answers are cached for 30 days, nil answers included. Failed lookups are
  not cached and are returned as errors, so the caller reports a gap.
  """

  import Ecto.Query

  alias Ravner.Repo
  alias Ravner.Scans.LicenseRegistryEntry

  @ttl_days 30
  @registry "https://registry.npmjs.org"

  @doc "True when registry lookups are switched on."
  def enabled?, do: Application.get_env(:ravner, :npm_license_registry, false) == true

  @doc """
  Returns `{:ok, licence | nil}` or `{:error, reason}` for an npm `name@version`.
  Served from cache when a fresh entry exists.
  """
  @spec fill(String.t(), String.t()) :: {:ok, String.t() | nil} | {:error, String.t()}
  def fill(name, version) do
    now = DateTime.utc_now()

    case cached(name, version, now) do
      %LicenseRegistryEntry{license: license} ->
        {:ok, license}

      nil ->
        with {:ok, license} <- fetch(name, version) do
          store(name, version, license, now)
          {:ok, license}
        end
    end
  end

  defp cached(name, version, now) do
    Repo.one(
      from e in LicenseRegistryEntry,
        where:
          e.ecosystem == "npm" and e.package == ^name and e.version == ^version and
            e.expires_at > ^now
    )
  end

  defp fetch(name, version) do
    # Only the slash of a scoped name is encoded (@scope/pkg -> @scope%2Fpkg), as the
    # registry expects. Encoding the whole name would also turn @ into %40.
    url = "#{@registry}/#{String.replace(name, "/", "%2F")}/#{URI.encode_www_form(version)}"

    opts =
      [retry: false, receive_timeout: 10_000]
      |> Keyword.merge(Application.get_env(:ravner, :npm_license_req_opts, []))

    case Req.get(url, opts) do
      {:ok, %Req.Response{status: 200, body: %{} = body}} ->
        {:ok, normalise(body["license"])}

      {:ok, %Req.Response{status: 404}} ->
        {:error, "not found in npm registry"}

      {:ok, %Req.Response{status: status}} ->
        {:error, "npm registry returned #{status}"}

      {:error, reason} ->
        {:error, "npm registry unreachable: #{inspect(reason)}"}
    end
  end

  defp normalise(license) when is_binary(license) and license != "", do: license

  defp normalise(%{"type" => type}) when is_binary(type) and type != "", do: type

  defp normalise(list) when is_list(list) do
    case Enum.flat_map(list, &List.wrap(normalise(&1))) do
      [] -> nil
      parts -> Enum.join(parts, " OR ")
    end
  end

  defp normalise(_), do: nil

  defp store(name, version, license, now) do
    attrs = %{
      ecosystem: "npm",
      package: name,
      version: version,
      license: license,
      queried_at: now,
      expires_at: DateTime.add(now, @ttl_days * 86_400, :second)
    }

    %LicenseRegistryEntry{}
    |> LicenseRegistryEntry.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:license, :queried_at, :expires_at, :updated_at]},
      conflict_target: [:ecosystem, :package, :version]
    )
  end
end
