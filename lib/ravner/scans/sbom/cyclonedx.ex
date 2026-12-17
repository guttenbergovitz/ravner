defmodule Ravner.Scans.Sbom.CycloneDx do
  @moduledoc """
  CycloneDX 1.5 JSON writer over `Ravner.Scans.Sbom.Model`.

  Adds what the older `SbomSerializer.generate/3` lacked: the `dependencies`
  graph (every component appears as a ref, even with no children), `scope`
  (dev packages `excluded`), and `licenses` (compound expressions as
  `expression`, a single SPDX-looking id as `id`, anything else as `name`).
  """

  alias Ravner.Scans.Sbom.Model

  @spec_version "1.5"
  @tool %{"vendor" => "Ravner", "name" => "Ravner ASM", "version" => "0.11.0"}

  @doc """
  Builds the BOM map.

  Options: `:serial_number` (default `urn:uuid:` + UUIDv4), `:timestamp`
  (ISO 8601 string, default now). Pass both for reproducible output.
  """
  @spec build(map(), Model.t(), keyword()) :: map()
  def build(%{name: name, version: version}, model, opts \\ []) do
    root_ref = "pkg:generic/#{slug(name)}@#{version}"

    components =
      Enum.map(model.components, fn c ->
        base = %{
          "type" => "library",
          "bom-ref" => c.purl,
          "name" => c.name,
          "version" => c.version,
          "purl" => c.purl,
          "scope" => c.scope
        }

        case licenses(c.license) do
          nil -> base
          lic -> Map.put(base, "licenses", lic)
        end
      end)

    dependencies =
      [%{"ref" => root_ref, "dependsOn" => model.root_purls}] ++
        Enum.map(model.components, fn c -> %{"ref" => c.purl, "dependsOn" => c.depends_on} end)

    %{
      "bomFormat" => "CycloneDX",
      "specVersion" => @spec_version,
      "serialNumber" => Keyword.get_lazy(opts, :serial_number, &serial/0),
      "version" => 1,
      "metadata" => %{
        "timestamp" => Keyword.get_lazy(opts, :timestamp, &now/0),
        "tools" => [@tool],
        "component" => %{
          "type" => "application",
          "bom-ref" => root_ref,
          "name" => name,
          "version" => version
        }
      },
      "components" => components,
      "dependencies" => dependencies
    }
  end

  @doc "JSON string of `build/3`."
  @spec encode(map(), Model.t(), keyword()) :: String.t()
  def encode(meta, model, opts \\ []),
    do: meta |> build(model, opts) |> Jason.encode!(pretty: true)

  defp licenses(nil), do: nil

  defp licenses(expr) do
    cond do
      String.contains?(expr, [" OR ", " AND ", " WITH ", "(", ")"]) ->
        [%{"expression" => expr}]

      Regex.match?(~r/\A[A-Za-z0-9.\-+]+\z/, expr) ->
        [%{"license" => %{"id" => expr}}]

      true ->
        [%{"license" => %{"name" => expr}}]
    end
  end

  defp slug(name), do: name |> String.downcase() |> String.replace(~r/[^a-z0-9._-]+/, "-")

  defp serial, do: "urn:uuid:#{Ecto.UUID.generate()}"

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
end
