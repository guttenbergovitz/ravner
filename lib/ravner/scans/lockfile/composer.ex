defmodule Ravner.Scans.Lockfile.Composer do
  @moduledoc """
  Parser for Composer `composer.lock` (JSON). `packages` are production,
  `packages-dev` are development.

  Composer locks one version per package name, so every `require` reference
  resolves by name. A reference with no locked package is recorded in
  `unresolved`. Platform requirements (`php`, `ext-*`, `lib-*`, `composer-*`) are
  not packages and are not edges; the count of skipped ones is noted in
  `limitations`.

  Direct dependencies come from `composer.json` (`require` and `require-dev`) when
  supplied. Without it, packages nothing depends on are treated as direct and
  that is noted in `limitations`.
  """

  alias Ravner.Scans.Lockfile.Graph

  @platform ~r/^(php$|ext-|lib-|composer-)/

  @doc """
  Parses `composer.lock` content. `manifest` is the decoded `composer.json`, or nil.
  """
  @spec parse(binary(), map() | nil) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse(content, manifest \\ nil) when is_binary(content) do
    case Jason.decode(content) do
      {:ok, %{"packages" => prod} = lock} when is_list(prod) ->
        dev = Map.get(lock, "packages-dev") || []
        {:ok, build(prod, dev, manifest)}

      {:ok, _} ->
        {:error, "not a composer.lock (no packages list)"}

      {:error, _} ->
        {:error, "invalid composer.lock"}
    end
  end

  defp build(prod, dev, manifest) do
    {g, names} =
      Enum.reduce([{prod, :production}, {dev, :development}], {Graph.new(), %{}}, fn {pkgs, type},
                                                                                     acc ->
        Enum.reduce(pkgs, acc, fn pkg, {g, names} ->
          name = pkg["name"]
          {k, g} = Graph.add_node(g, name, pkg["version"], type)
          {g, Map.put(names, name, k)}
        end)
      end)

    {g, skipped} =
      Enum.reduce(prod ++ dev, {g, 0}, fn pkg, {g, skipped} ->
        parent = Graph.key(pkg["name"], pkg["version"])

        Enum.reduce(Map.keys(pkg["require"] || %{}), {g, skipped}, fn req, {g, s} ->
          cond do
            Regex.match?(@platform, req) ->
              {g, s + 1}

            Map.has_key?(names, req) ->
              {Graph.add_edge(g, parent, names[req]), s}

            true ->
              {record_unresolved(g, req, "dependency of #{parent} not found in composer.lock"), s}
          end
        end)
      end)

    {g, root_note} = mark_roots(g, names, manifest)

    g
    |> Graph.calculate_depths()
    |> then(fn g ->
      %{
        g
        | limitations:
            g.limitations ++
              Enum.reject([root_note, platform_note(skipped)], fn n -> is_nil(n) end)
      }
    end)
  end

  defp mark_roots(g, names, manifest) when is_map(manifest) do
    g =
      manifest
      |> reqs("require")
      |> Enum.reduce(g, fn name, g -> mark_named(g, names, name, :production) end)

    g =
      manifest
      |> reqs("require-dev")
      |> Enum.reduce(g, fn name, g -> mark_named(g, names, name, :development) end)

    {g, nil}
  end

  defp mark_roots(g, _names, nil) do
    g.nodes
    |> Enum.filter(fn {_k, n} -> n.parents == [] end)
    |> Enum.reduce(g, fn {k, _}, g -> Graph.mark_root(g, k) end)
    |> then(&{&1, "direct dependencies inferred from unreferenced packages (no composer.json)"})
  end

  defp reqs(manifest, field) do
    manifest
    |> Map.get(field, %{})
    |> Map.keys()
    |> Enum.reject(&Regex.match?(@platform, &1))
  end

  defp mark_named(g, names, name, type) do
    case Map.fetch(names, name) do
      {:ok, k} -> Graph.mark_root(g, k, type)
      :error -> record_unresolved(g, name, "root dependency not found in composer.lock")
    end
  end

  defp platform_note(0), do: nil

  defp platform_note(n),
    do: "#{n} platform requirements (php, ext-*, lib-*, composer-*) skipped: not packages"

  defp record_unresolved(g, name, reason) do
    %{g | unresolved: g.unresolved ++ [%{package: name, reason: reason}]}
  end
end
