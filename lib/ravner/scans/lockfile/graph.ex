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
    |> note_cycles()
  end

  @doc "Keys of nodes that are not the child of any other node."
  @spec unreferenced_keys(t()) :: [String.t()]
  def unreferenced_keys(%__MODULE__{nodes: nodes}) do
    for {k, n} <- nodes, n.parents == [], do: k
  end

  @doc """
  Strongly connected groups that contain a cycle (size > 1, or a self-loop), as
  lists of node keys. Tarjan's algorithm. Empty for an acyclic graph.
  """
  @spec cycles(t()) :: [[String.t()]]
  def cycles(%__MODULE__{nodes: nodes}) do
    {_index, _stack, _on, _idx, sccs} =
      nodes
      |> Map.keys()
      |> Enum.sort()
      |> Enum.reduce({0, [], MapSet.new(), %{}, []}, fn k, {_, _, _, _, _} = st ->
        {i, stk, on, idx, out} = st
        if Map.has_key?(idx, k), do: st, else: strong(k, nodes, i, stk, on, idx, out)
      end)

    Enum.filter(sccs, fn
      [single] -> single in nodes[single].children
      _ -> true
    end)
  end

  defp strong(v, nodes, index, stack, on, idx, out) do
    idx = Map.put(idx, v, {index, index})
    stack = [v | stack]
    on = MapSet.put(on, v)

    {index, stack, on, idx, out} =
      nodes[v].children
      |> Enum.sort()
      |> Enum.reduce({index + 1, stack, on, idx, out}, fn w, {i, stk, on, idx, out} ->
        cond do
          not Map.has_key?(idx, w) ->
            {i, stk, on, idx, out} = strong(w, nodes, i, stk, on, idx, out)
            {v_index, low_v} = idx[v]
            {_, low_w} = idx[w]
            {i, stk, on, Map.put(idx, v, {v_index, min(low_v, low_w)}), out}

          MapSet.member?(on, w) ->
            {v_index, low_v} = idx[v]
            {w_index, _} = idx[w]
            {i, stk, on, Map.put(idx, v, {v_index, min(low_v, w_index)}), out}

          true ->
            {i, stk, on, idx, out}
        end
      end)

    {v_index, v_low} = idx[v]

    if v_low == v_index do
      {group, rest} = pop_group(stack, v, [])
      {index, rest, Enum.reduce(group, on, &MapSet.delete(&2, &1)), idx, [Enum.sort(group) | out]}
    else
      {index, stack, on, idx, out}
    end
  end

  defp pop_group([v | rest], v, acc), do: {[v | acc], rest}
  defp pop_group([w | rest], v, acc), do: pop_group(rest, v, [w | acc])

  @doc """
  Shortest path from a root to `key` as a list of keys (root first), or nil if
  the node is unreachable from the roots. This is the path to show for a
  vulnerable package; atnp follows the first parent instead, which need not be
  the shortest.
  """
  @spec shortest_path(t(), String.t()) :: [String.t()] | nil
  def shortest_path(%__MODULE__{} = g, key) do
    if key in g.roots, do: [key], else: bfs_path(g, g.roots, key, %{})
  end

  defp bfs_path(_g, [], _target, _prev), do: nil

  defp bfs_path(g, frontier, target, prev) do
    {next, prev} =
      Enum.reduce(frontier, {[], prev}, fn k, {acc, prev} ->
        Enum.reduce(g.nodes[k].children, {acc, prev}, fn c, {acc, prev} ->
          if Map.has_key?(prev, c) or c in g.roots,
            do: {acc, prev},
            else: {[c | acc], Map.put(prev, c, k)}
        end)
      end)

    if Map.has_key?(prev, target) do
      rebuild(prev, target, [target])
    else
      bfs_path(g, Enum.reverse(next), target, prev)
    end
  end

  defp rebuild(prev, k, acc) do
    case Map.fetch(prev, k) do
      {:ok, parent} -> rebuild(prev, parent, [parent | acc])
      :error -> acc
    end
  end

  @doc """
  Every simple path (no repeated node) from a root to `key`, up to `limit` paths.
  Cycles cannot make it loop. Returns `{paths, truncated?}`.
  """
  @spec all_paths(t(), String.t(), pos_integer()) :: {[[String.t()]], boolean()}
  def all_paths(%__MODULE__{} = g, key, limit \\ 10) do
    {found, truncated?} =
      Enum.reduce_while(g.roots, {[], false}, fn root, {acc, _} ->
        {acc, trunc?} = collect(g, root, key, [root], acc, limit)

        if length(acc) >= limit,
          do: {:halt, {acc, trunc? or length(acc) >= limit}},
          else: {:cont, {acc, trunc?}}
      end)

    {Enum.reverse(found), truncated?}
  end

  defp collect(_g, _cur, _target, _path, acc, limit) when length(acc) >= limit, do: {acc, true}

  defp collect(_g, cur, target, path, acc, _limit) when cur == target,
    do: {[Enum.reverse(path) | acc], false}

  defp collect(g, cur, target, path, acc, limit) do
    Enum.reduce(g.nodes[cur].children, {acc, false}, fn child, {acc, trunc?} ->
      if child in path or length(acc) >= limit do
        {acc, trunc? or length(acc) >= limit}
      else
        {acc, t} = collect(g, child, target, [child | path], acc, limit)
        {acc, trunc? or t}
      end
    end)
  end

  @doc """
  Adds one `limitations` entry per dependency cycle, so a cycle is reported and
  not silently absorbed by the BFS.
  """
  @spec note_cycles(t()) :: t()
  def note_cycles(%__MODULE__{} = g) do
    notes =
      for group <- cycles(g),
          note = "dependency cycle among #{length(group)} packages: " <> Enum.join(group, ", "),
          note not in g.limitations,
          do: note

    %{g | limitations: g.limitations ++ notes}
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
