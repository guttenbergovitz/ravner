defmodule Ravner.Scans.Sbom.Model do
  @moduledoc """
  Format-neutral SBOM model built from a `Ravner.Scans.Lockfile.Graph`.

  Both the CycloneDX and SPDX writers read this, so the two formats cannot
  disagree about which components exist, how they depend on each other, or
  which are dev-only. Components are sorted by purl, so output is stable for
  the same input.

  Scope: a `:development` node is `excluded` (not shipped); everything else is
  `required`. `licenses` maps `"name@version"` to a declared license expression.
  """

  alias Ravner.Scans.{License, SbomSerializer}
  alias Ravner.Scans.Lockfile.Graph

  @type component :: %{
          name: String.t(),
          version: String.t(),
          purl: String.t(),
          scope: String.t(),
          direct: boolean(),
          license: String.t() | nil,
          depends_on: [String.t()]
        }

  @type t :: %{root_purls: [String.t()], components: [component()]}

  @doc """
  Builds the model. `ecosystem` is the purl type source (e.g. `"npm"`); the graph
  does not record it. Options: `:licenses` (map of `"name@version"` to expression).
  """
  @spec from_graph(Graph.t(), String.t(), keyword()) :: t()
  def from_graph(%Graph{} = graph, ecosystem, opts \\ []) do
    licenses = Keyword.get(opts, :licenses, %{})

    purl_of = fn key ->
      node = Map.fetch!(graph.nodes, key)
      SbomSerializer.purl(ecosystem, node.name, node.version)
    end

    components =
      graph.nodes
      |> Enum.map(fn {key, node} ->
        %{
          name: node.name,
          version: node.version,
          purl: purl_of.(key),
          scope: if(node.type == :development, do: "excluded", else: "required"),
          direct: node.direct,
          license: Map.get(licenses, key),
          depends_on:
            node.children |> Enum.filter(&Map.has_key?(graph.nodes, &1)) |> Enum.map(purl_of)
        }
      end)
      |> Enum.sort_by(& &1.purl)

    %{
      root_purls:
        graph.roots
        |> Enum.filter(&Map.has_key?(graph.nodes, &1))
        |> Enum.map(purl_of)
        |> Enum.sort(),
      components: components
    }
  end

  @doc "Expression as a license string safe to emit, or nil when it is not recognisable."
  @spec license_expression(String.t() | nil) :: String.t() | nil
  def license_expression(nil), do: nil

  def license_expression(expr) when is_binary(expr) do
    case License.classify(expr) do
      {:unknown, _} -> nil
      {:missing, _} -> nil
      _ -> String.trim(expr)
    end
  end
end
