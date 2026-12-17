defmodule Ravner.Scans.Lockfile.Hex do
  @moduledoc """
  Parser for Elixir `mix.lock` (Hex packages).

  `mix.lock` records every resolved Hex package with its version, but not which
  packages are direct dependencies or development-only. So every package is a
  production node, `direct` is false, and the graph carries a limitation. That
  limitation makes the policy raise the decision to REVIEW (resolution floor)
  rather than treat the classification as known.
  """

  alias Ravner.Scans.Lockfile.Graph

  @entry ~r/"([^"]+)":\s*\{:hex,\s*:([A-Za-z0-9_]+),\s*"([^"]+)"/

  @spec parse(binary()) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse(content) when is_binary(content) do
    entries = Regex.scan(@entry, content)

    cond do
      not String.contains?(content, ":hex") ->
        {:error, "not a mix.lock (no Hex entries)"}

      entries == [] ->
        {:error, "mix.lock has no parseable Hex entries"}

      true ->
        graph =
          Enum.reduce(entries, Graph.new(), fn [_, _key, name, version], g ->
            {_k, g} = Graph.add_node(g, name, version, :production)
            g
          end)

        {:ok,
         %{
           graph
           | limitations: [
               "mix.lock does not record direct or development-only packages; all treated as production"
             ]
         }}
    end
  end
end
