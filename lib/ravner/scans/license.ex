defmodule Ravner.Scans.License do
  @moduledoc """
  Classifies package licenses by legal risk: `permissive`, `copyleft`, `unknown`
  (declared but not recognised) or `missing` (nothing declared).

  Port of angry-turnip `internal/license`, with the classifier rewritten. atnp
  matches substrings, so `GPL-3.0 AND MIT` comes out permissive and `CC-BY-SA-4.0`
  comes out unknown. This module parses the SPDX expression instead:

    * `AND` takes the most restrictive term: any copyleft term makes it copyleft.
    * `OR` takes the most permissive choice: a permissive alternative wins.
    * `WITH` exceptions are dropped; the base license decides.
    * Anything not in the table is `unknown`, and listed in `unrecognised`.

  Input is decoded lockfile data: `npm` `package-lock.json` (v2/v3) and
  `composer.lock`. The license string is kept as declared.
  """

  @permissive ~w(
    0BSD Apache-2.0 Artistic-2.0 BSD-2-Clause BSD-3-Clause BSD-3-Clause-Clear
    BSL-1.0 BlueOak-1.0.0 CC0-1.0 ISC MIT MIT-0 PSF-2.0 Python-2.0 Unlicense
    WTFPL Zlib
  )

  @permissive_upper Enum.map(@permissive, &String.upcase/1)

  @copyleft_prefixes ~w(GPL- AGPL- LGPL- MPL- EPL- EUPL- CDDL- CC-BY-SA- OSL- GPL AGPL LGPL)

  @type category :: :permissive | :copyleft | :unknown | :missing

  @type finding :: %{
          name: String.t(),
          version: String.t(),
          license: String.t() | nil,
          category: category(),
          unrecognised: [String.t()]
        }

  # ── Classification ─────────────────────────────────────────────────────────

  @doc "Classifies one declared license string."
  @spec classify(String.t() | nil) :: {category(), [String.t()]}
  def classify(nil), do: {:missing, []}

  def classify(license) when is_binary(license) do
    case String.trim(license) do
      "" ->
        {:missing, []}

      trimmed ->
        case parse(trimmed) do
          {:ok, tree} -> {eval(tree), unrecognised(tree)}
          :error -> {:unknown, [trimmed]}
        end
    end
  end

  @doc "Classifies a list of components (`%{name, version, license}`), sorted by name then version."
  @spec analyze([map()]) :: [finding()]
  def analyze(components) do
    components
    |> Enum.map(fn c ->
      {category, unrec} = classify(c[:license])

      %{
        name: c.name,
        version: c.version,
        license: c[:license],
        category: category,
        unrecognised: unrec
      }
    end)
    |> Enum.sort_by(&{&1.name, &1.version})
  end

  @doc "Counts findings per category."
  @spec summary([finding()]) :: %{category() => non_neg_integer()}
  def summary(findings) do
    base = %{permissive: 0, copyleft: 0, unknown: 0, missing: 0}
    Enum.reduce(findings, base, fn f, acc -> Map.update!(acc, f.category, &(&1 + 1)) end)
  end

  # ── Lockfile extraction ────────────────────────────────────────────────────

  @doc """
  Components from a decoded `package-lock.json`. Root and entries without a
  version are skipped. The name comes from the entry or the last `node_modules/`
  segment of its key.
  """
  @spec from_npm_lock(map()) :: [map()]
  def from_npm_lock(%{"packages" => packages}) when is_map(packages) do
    Enum.flat_map(packages, fn {key, pkg} ->
      version = if is_map(pkg), do: pkg["version"]

      if key != "" and is_binary(version) do
        case npm_name(key, pkg) do
          nil -> []
          name -> [%{name: name, version: version, license: npm_license(pkg["license"])}]
        end
      else
        []
      end
    end)
  end

  def from_npm_lock(_), do: []

  @doc "Components from a decoded `composer.lock` (`packages` and `packages-dev`)."
  @spec from_composer_lock(map()) :: [map()]
  def from_composer_lock(lock) when is_map(lock) do
    (List.wrap(lock["packages"]) ++ List.wrap(lock["packages-dev"]))
    |> Enum.flat_map(fn pkg ->
      name = pkg["name"]
      version = pkg["version"] |> to_string() |> String.trim_leading("v")

      if is_binary(name) and name != "" and version != "" do
        licenses = pkg["license"] |> List.wrap() |> Enum.filter(&is_binary/1)
        [%{name: name, version: version, license: composer_license(licenses)}]
      else
        []
      end
    end)
  end

  def from_composer_lock(_), do: []

  defp npm_name(key, pkg) do
    case pkg["name"] do
      n when is_binary(n) and n != "" ->
        n

      _ ->
        case String.split(key, "node_modules/") do
          parts when length(parts) > 1 -> List.last(parts)
          _ -> nil
        end
    end
  end

  defp npm_license(nil), do: nil
  defp npm_license(s) when is_binary(s), do: s
  defp npm_license(list) when is_list(list), do: list |> Enum.filter(&is_binary/1) |> join_or()
  defp npm_license(%{"type" => t}) when is_binary(t), do: t
  defp npm_license(_), do: nil

  defp composer_license([]), do: nil
  defp composer_license(list), do: join_or(list)

  defp join_or(list) do
    case Enum.reject(list, &(String.trim(&1) == "")) do
      [] -> nil
      items -> Enum.join(items, " OR ")
    end
  end

  # ── SPDX expression parsing ────────────────────────────────────────────────
  # Grammar: or := and ("OR" and)* ; and := atom ("AND" atom)* ;
  #          atom := "(" or ")" | id ["WITH" id]

  defp parse(text) do
    tokens =
      text
      |> String.replace("(", " ( ")
      |> String.replace(")", " ) ")
      |> String.split()

    case parse_or(tokens) do
      {tree, []} -> {:ok, tree}
      _ -> :error
    end
  end

  defp parse_or(tokens) do
    {first, rest} = parse_and(tokens)
    collect(:or, "OR", first, rest, &parse_and/1)
  end

  defp parse_and(tokens) do
    {first, rest} = parse_atom(tokens)
    collect(:and, "AND", first, rest, &parse_atom/1)
  end

  defp collect(op, word, first, [t | rest], next) do
    if String.upcase(t) == word do
      {second, rest2} = next.(rest)
      collect(op, word, combine(op, first, second), rest2, next)
    else
      {first, [t | rest]}
    end
  end

  defp collect(_op, _word, first, [], _next), do: {first, []}

  defp combine(op, {op, xs}, b), do: {op, xs ++ [b]}
  defp combine(op, a, b), do: {op, [a, b]}

  defp parse_atom(["(" | rest]) do
    case parse_or(rest) do
      {tree, [")" | rest2]} -> {tree, rest2}
      _ -> {{:bad, :unbalanced}, []}
    end
  end

  defp parse_atom([id, "WITH", _exc | rest]), do: {{:leaf, id}, rest}
  defp parse_atom([id | rest]) when id not in ["(", ")", "AND", "OR"], do: {{:leaf, id}, rest}
  defp parse_atom(_), do: {{:bad, :token}, []}

  defp eval({:leaf, id}) do
    cond do
      String.upcase(id) in @permissive_upper -> :permissive
      copyleft?(id) -> :copyleft
      true -> :unknown
    end
  end

  defp eval({:and, xs}) do
    cats = Enum.map(xs, &eval/1)

    cond do
      :copyleft in cats -> :copyleft
      :unknown in cats -> :unknown
      true -> :permissive
    end
  end

  defp eval({:or, xs}) do
    cats = Enum.map(xs, &eval/1)

    cond do
      :permissive in cats -> :permissive
      Enum.all?(cats, &(&1 == :copyleft)) -> :copyleft
      true -> :unknown
    end
  end

  defp eval({:bad, _}), do: :unknown

  defp unrecognised({:leaf, id}), do: if(eval({:leaf, id}) == :unknown, do: [id], else: [])
  defp unrecognised({op, xs}) when op in [:and, :or], do: Enum.flat_map(xs, &unrecognised/1)
  defp unrecognised({:bad, _}), do: []

  defp copyleft?(id) do
    up = String.upcase(id)
    Enum.any?(@copyleft_prefixes, &String.starts_with?(up, String.upcase(&1)))
  end
end
