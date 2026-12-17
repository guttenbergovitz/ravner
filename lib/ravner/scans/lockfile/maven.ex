defmodule Ravner.Scans.Lockfile.Maven do
  @moduledoc """
  Parser for Maven `pom.xml` manifests, using OTP's `xmerl` (no extra dependency).

  A `pom.xml` is a manifest, not a resolution: it declares direct dependencies
  and may inherit properties and `dependencyManagement` from parent POMs. This
  parser therefore produces the direct dependencies only, with no edges. Its
  `limitations` say so, and the coverage is reported as partial.

  Inputs:

    * `pom`: the content of the POM being scanned.
    * `parents`: the contents of its ancestor POMs, nearest first. Locating them
      (`<parent><relativePath>`, default `../pom.xml`) is the caller's job, so this
      module does no file IO.

  Versions come from the dependency itself, then from `dependencyManagement`
  (child first, then ancestors). A dependency whose version is in none of the
  provided POMs (for example inherited from an external parent or BOM) is recorded
  in `unresolved`, never dropped.

  Interpolation covers `${property}` from the merged properties of the chain and
  the built-ins `project.version`, `project.groupId`, `project.artifactId` and
  their short forms.

  Scope `test` maps to `development`; all other scopes map to `production`.
  """

  alias Ravner.Scans.Lockfile.Graph

  @max_depth 5

  @partial "Maven pom.xml is a manifest: direct declarations and parent POM hierarchy only; transitive dependencies need a lock file or effective POM"

  @doc "Parses a `pom.xml`. `parents` are ancestor POM contents, nearest first."
  @spec parse(binary(), [binary()]) :: {:ok, Graph.t()} | {:error, String.t()}
  def parse(pom, parents \\ []) when is_binary(pom) and is_list(parents) do
    with {:ok, doc} <- load(pom, "pom.xml"),
         {:ok, parent_docs} <- load_parents(parents) do
      {:ok, build(doc, parent_docs)}
    end
  end

  # ── XML access ─────────────────────────────────────────────────────────────

  defp load(xml, label) do
    {doc, _} = :xmerl_scan.string(String.to_charlist(xml), quiet: true)

    case doc do
      {:xmlElement, :project, _, _, _, _, _, _, _, _, _, _} -> {:ok, doc}
      _ -> {:error, "#{label} is not a Maven POM (root is not <project>)"}
    end
  catch
    :exit, _ -> {:error, "#{label} is not well-formed XML"}
  end

  defp load_parents(parents) do
    Enum.reduce_while(parents, {:ok, []}, fn xml, {:ok, acc} ->
      case load(xml, "parent POM") do
        {:ok, doc} -> {:cont, {:ok, acc ++ [doc]}}
        error -> {:halt, error}
      end
    end)
  end

  defp xpath(node, path) do
    case :xmerl_xpath.string(String.to_charlist(path), node) do
      list when is_list(list) -> list
    end
  end

  defp text(node, path) do
    case :xmerl_xpath.string(String.to_charlist("string(#{path})"), node) do
      {:xmlObj, :string, s} -> s |> List.to_string() |> String.trim()
      _ -> ""
    end
  end

  defp elem_name({:xmlElement, name, _, _, _, _, _, _, _, _, _, _}), do: Atom.to_string(name)

  # ── Building ───────────────────────────────────────────────────────────────

  defp build(doc, parent_docs) do
    chain = [doc | parent_docs]
    props = merged_properties(chain)

    group = first_text(chain, "groupId")
    artifact = text(doc, "artifactId")
    version = first_text(chain, "version")

    builtins = %{
      "project.version" => version,
      "version" => version,
      "pom.version" => version,
      "project.groupId" => group,
      "groupId" => group,
      "project.artifactId" => artifact,
      "artifactId" => artifact
    }

    vars = Map.merge(builtins, props)
    managed = managed_versions(chain, vars)

    {g, unresolved} =
      doc
      |> xpath("/project/dependencies/dependency")
      |> Enum.reduce({Graph.new(), []}, fn dep, {g, bad} ->
        coords = {text(dep, "groupId"), text(dep, "artifactId")}
        name = coords |> Tuple.to_list() |> Enum.join(":")
        raw = text(dep, "version")
        scope = text(dep, "scope")

        version_raw =
          if raw == "", do: Map.get(managed, coords), else: interpolate(raw, vars)

        cond do
          version_raw == nil ->
            {g,
             [
               {name,
                "version not declared and not managed in the provided POMs (external parent or BOM?)"}
               | bad
             ]}

          String.contains?(version_raw, "${") ->
            {g,
             [{name, "version property not defined in the provided POMs: #{version_raw}"} | bad]}

          true ->
            type = if scope == "test", do: :development, else: :production
            {k, g} = Graph.add_node(g, name, version_raw, type)
            {Graph.mark_root(g, k, type), bad}
        end
      end)

    unresolved_entries =
      unresolved
      |> Enum.reverse()
      |> Enum.map(fn {name, reason} -> %{package: name, reason: reason} end)

    g = Graph.calculate_depths(%{g | unresolved: unresolved_entries})
    %{g | limitations: g.limitations ++ [@partial]}
  end

  # Properties from the chain, the root ancestor first so the child overrides.
  defp merged_properties(chain) do
    chain
    |> Enum.reverse()
    |> Enum.reduce(%{}, fn doc, acc ->
      doc
      |> xpath("/project/properties/*")
      |> Enum.reduce(acc, fn el, acc -> Map.put(acc, elem_name(el), text(el, ".")) end)
    end)
  end

  defp first_text(chain, field) do
    Enum.find_value(chain, "", fn doc ->
      case text(doc, "/project/#{field}") do
        "" -> if field in ["groupId", "version"], do: parent_text(doc, field), else: nil
        value -> value
      end
    end)
  end

  defp parent_text(doc, field), do: text(doc, "/project/parent/#{field}") |> blank_to_nil()

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(v), do: v

  # Managed versions: child first, then ancestors (nearest first). First declaration wins.
  defp managed_versions(chain, vars) do
    chain
    |> Enum.reduce(%{}, fn doc, acc ->
      doc
      |> xpath("/project/dependencyManagement/dependencies/dependency")
      |> Enum.reduce(acc, fn dep, acc ->
        coords = {text(dep, "groupId"), text(dep, "artifactId")}
        version = text(dep, "version")

        if version == "" or Map.has_key?(acc, coords) do
          acc
        else
          Map.put(acc, coords, interpolate(version, vars))
        end
      end)
    end)
  end

  # ── Interpolation ──────────────────────────────────────────────────────────

  defp interpolate(value, vars), do: interpolate(value, vars, @max_depth)

  defp interpolate(value, _vars, 0), do: value

  defp interpolate(value, vars, depth) do
    replaced =
      Regex.replace(~r/\$\{([^}]+)\}/, value, fn whole, name ->
        case Map.get(vars, name) do
          nil -> whole
          v -> v
        end
      end)

    if replaced == value, do: value, else: interpolate(replaced, vars, depth - 1)
  end
end
