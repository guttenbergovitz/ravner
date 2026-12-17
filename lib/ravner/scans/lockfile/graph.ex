defmodule Ravner.Scans.Lockfile.Graph do
  @moduledoc """
  Immutable dependency graph shared by all lockfile parsers.

  Nodes are keyed by `"name@version"`. Each node records whether it is a direct
  dependency of the project, its minimum depth from the roots (BFS), and its
  parent and child keys, so a vulnerability can be traced back to the direct
  dependency that pulled it in.

  `ambiguous` lists edges that matched more than one candidate version, and
  `unresolved` lists dependencies that could not be matched to any locked
  package. Neither is silently dropped.
  """

  @type graph_node :: %{
          name: String.t(),
          version: String.t(),
          type: :production | :development,
          direct: boolean(),
          depth: non_neg_integer() | nil,
          children: [String.t()],
          parents: [String.t()]
        }

  @type t :: %__MODULE__{
          nodes: %{optional(String.t()) => graph_node()},
          roots: [String.t()],
          ambiguous: [map()],
          unresolved: [map()],
          limitations: [String.t()]
        }

  defstruct nodes: %{}, roots: [], ambiguous: [], unresolved: [], limitations: []

  @spec new() :: t()
  def new, do: %__MODULE__{}

  @spec key(String.t(), String.t()) :: String.t()
  def key(name, version), do: name <> "@" <> version

  @doc "Adds a node. Returns `{key, graph}`; an existing node is kept as is."
  @spec add_node(t(), String.t(), String.t(), :production | :development) :: {String.t(), t()}
  def add_node(%__MODULE__{} = g, name, version, type) do
    k = key(name, version)

    if Map.has_key?(g.nodes, k) do
      {k, g}
    else
      node = %{
        name: name,
        version: version,
        type: type,
        direct: false,
        depth: nil,
        children: [],
        parents: []
      }

      {k, %{g | nodes: Map.put(g.nodes, k, node)}}
    end
  end

  @doc "Adds a parent -> child edge once. Both keys must already exist."
  @spec add_edge(t(), String.t(), String.t()) :: t()
  def add_edge(%__MODULE__{} = g, parent, child) do
    if Map.has_key?(g.nodes, parent) and Map.has_key?(g.nodes, child) do
      nodes =
        g.nodes
        |> Map.update!(parent, fn n -> %{n | children: add_unique(n.children, child)} end)
        |> Map.update!(child, fn n -> %{n | parents: add_unique(n.parents, parent)} end)

      %{g | nodes: nodes}
    else
      g
    end
  end

  @doc """
  Marks a node as a direct dependency of the project. `type` overrides the node
  type (used for root dev dependencies).
  """
  @spec mark_root(t(), String.t(), :production | :development | nil) :: t()
  def mark_root(%__MODULE__{} = g, k, type \\ nil) do
    if Map.has_key?(g.nodes, k) do
      nodes =
        Map.update!(g.nodes, k, fn n ->
          %{n | direct: true, type: type || n.type}
        end)

      %{g | nodes: nodes, roots: add_unique(g.roots, k)}
    else
      g
    end
  end

  @doc """
  Computes the minimum depth of every node from the roots (roots are depth 0).

  Level-by-level BFS: a node is only re-queued when a strictly shorter path is
  found, so cycles terminate.
  """
  @spec calculate_depths(t()) :: t()
  def calculate_depths(%__MODULE__{} = g) do
    nodes =
      Map.new(g.nodes, fn {k, n} ->
        {k, %{n | depth: if(k in g.roots, do: 0, else: nil)}}
      end)

    %{g | nodes: bfs(nodes, g.roots, 0)}
  end

  @doc "Keys of nodes that are not the child of any other node."
  @spec unreferenced_keys(t()) :: [String.t()]
  def unreferenced_keys(%__MODULE__{nodes: nodes}) do
    for {k, n} <- nodes, n.parents == [], do: k
  end

  defp bfs(nodes, [], _depth), do: nodes

  defp bfs(nodes, frontier, depth) do
    {nodes, next} =
      frontier
      |> Enum.flat_map(fn k -> nodes[k].children end)
      |> Enum.uniq()
      |> Enum.reduce({nodes, []}, fn child, {ns, acc} ->
        case ns[child].depth do
          d when is_nil(d) or d > depth + 1 ->
            {Map.update!(ns, child, &%{&1 | depth: depth + 1}), [child | acc]}

          _ ->
            {ns, acc}
        end
      end)

    bfs(nodes, Enum.reverse(next), depth + 1)
  end

  defp add_unique(list, item) do
    if item in list, do: list, else: list ++ [item]
  end
end
