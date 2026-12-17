defmodule Ravner.Scans.Sbom.Spdx do
  @moduledoc """
  SPDX 2.3 JSON writer over `Ravner.Scans.Sbom.Model`.

  Package SPDXIDs are `SPDXRef-Package-<name>-<hash>`, where the hash is the
  first 12 hex chars of SHA-256 over the purl. Two versions of one package, or
  two names that sanitise to the same text, therefore never collide. Characters
  outside `[A-Za-z0-9.-]` are replaced, as SPDX requires.

  `licenseDeclared` is the expression when it is recognisable, otherwise
  `NOASSERTION`. Undeclared and unrecognised licenses are both `NOASSERTION` here;
  the classification that tells them apart lives in `Ravner.Scans.License`.
  """

  alias Ravner.Scans.Sbom.Model

  @tool "Ravner-ASM-0.11.0"

  @doc """
  Builds the SPDX document map.

  Options: `:namespace` (document namespace URI, default under
  `https://ravner.local/spdx/` with a fresh UUID), `:created` (ISO 8601, default now).
  """
  @spec build(map(), Model.t(), keyword()) :: map()
  def build(%{name: name, version: version}, model, opts \\ []) do
    root_id = "SPDXRef-Application-" <> sid(name)

    packages =
      [
        %{
          "name" => name,
          "SPDXID" => root_id,
          "versionInfo" => version,
          "downloadLocation" => "NOASSERTION",
          "filesAnalyzed" => false
        }
      ] ++
        Enum.map(model.components, fn c ->
          %{
            "name" => c.name,
            "SPDXID" => spdx_id(c.name, c.purl),
            "versionInfo" => c.version,
            "downloadLocation" => "NOASSERTION",
            "filesAnalyzed" => false,
            "licenseConcluded" => "NOASSERTION",
            "licenseDeclared" => Model.license_expression(c.license) || "NOASSERTION",
            "externalRefs" => [
              %{
                "referenceCategory" => "PACKAGE-MANAGER",
                "referenceType" => "purl",
                "referenceLocator" => c.purl
              }
            ]
          }
        end)

    purl_ids = Map.new(model.components, &{&1.purl, spdx_id(&1.name, &1.purl)})

    relationships =
      [
        %{
          "spdxElementId" => "SPDXRef-DOCUMENT",
          "relationshipType" => "DESCRIBES",
          "relatedSpdxElement" => root_id
        }
      ] ++
        Enum.map(model.root_purls, &rel(root_id, "DEPENDS_ON", Map.fetch!(purl_ids, &1))) ++
        Enum.flat_map(model.components, fn c ->
          Enum.map(c.depends_on, &rel(purl_ids[c.purl], "DEPENDS_ON", Map.fetch!(purl_ids, &1)))
        end)

    %{
      "spdxVersion" => "SPDX-2.3",
      "dataLicense" => "CC0-1.0",
      "SPDXID" => "SPDXRef-DOCUMENT",
      "name" => name,
      "documentNamespace" =>
        Keyword.get_lazy(opts, :namespace, fn ->
          "https://ravner.local/spdx/#{sid(name)}-#{Ecto.UUID.generate()}"
        end),
      "creationInfo" => %{
        "created" => Keyword.get_lazy(opts, :created, &now/0),
        "creators" => ["Tool: #{@tool}"]
      },
      "packages" => packages,
      "relationships" => relationships
    }
  end

  @doc "JSON string of `build/3`."
  @spec encode(map(), Model.t(), keyword()) :: String.t()
  def encode(meta, model, opts \\ []),
    do: meta |> build(model, opts) |> Jason.encode!(pretty: true)

  @doc "The SPDXID a component gets. Exposed so tests can check uniqueness."
  @spec spdx_id(String.t(), String.t()) :: String.t()
  def spdx_id(name, purl) do
    hash = :sha256 |> :crypto.hash(purl) |> Base.encode16(case: :lower) |> binary_part(0, 12)
    "SPDXRef-Package-#{sid(name)}-#{hash}"
  end

  defp rel(from, type, to),
    do: %{"spdxElementId" => from, "relationshipType" => type, "relatedSpdxElement" => to}

  defp sid(s), do: s |> String.replace(~r/[^A-Za-z0-9.\-]+/, "-") |> String.trim("-")

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
end
