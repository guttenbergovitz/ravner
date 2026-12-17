defmodule Ravner.Scans.Lockfile.ParityTest do
  @moduledoc """
  Parity with angry-turnip on the test-project fixtures.

  `test/fixtures/parity/<eco>/expected.json` is a reduced golden taken from
  `atnp scan --output json` on the same lockfile. For each ecosystem the port
  must produce the same packages, versions, production/development type, direct
  flag and dependency edges.

  A difference is a failure unless it is listed in `@known_differences` with the
  reason. Such a difference is one where atnp is wrong, not a port gap.
  """
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Cargo, Composer, GoMod, Maven, Npm, Pnpm, Python, Yarn}

  # Known differences, each with the reason. These are cases where atnp is wrong,
  # so the port is expected to differ in the stated way.
  @known_differences %{
    "pnpm_v9" =>
      "atnp reads only the v9 packages section: 3 of 145 packages, completeness reported as complete",
    "yarn_classic_ranges" =>
      "atnp marks range-specified entries as direct; only package.json roots are direct"
  }

  @fixtures_dir Path.expand("../../../fixtures/parity", __DIR__)

  defp read(eco, file), do: File.read!(Path.join([@fixtures_dir, eco, file]))

  defp expected(eco) do
    @fixtures_dir
    |> Path.join(eco)
    |> Path.join("expected.json")
    |> File.read!()
    |> Jason.decode!()
  end

  defp golden(fixture) do
    @fixtures_dir
    |> Path.join(fixture)
    |> Path.join("atnp_golden.json")
    |> File.read!()
    |> Jason.decode!()
  end

  # Projects a Lockfile.Graph onto the same shape as the golden file.
  defp project(graph) do
    graph.nodes
    |> Enum.map(fn {_key, n} ->
      %{
        "name" => n.name,
        "version" => n.version,
        "type" => Atom.to_string(n.type),
        "direct" => n.direct,
        "depends_on" => n.children |> Enum.sort()
      }
    end)
    |> Enum.sort_by(&{&1["name"], &1["version"]})
  end

  defp parsed(eco) do
    graph =
      case eco do
        "npm" -> ok!(Npm.parse(read(eco, "package-lock.json")))
        "python" -> ok!(Python.parse_uv(read(eco, "uv.lock")))
        "go" -> ok!(GoMod.parse(read(eco, "go.mod")))
        "java" -> ok!(Maven.parse(read(eco, "pom.xml")))
        "php" -> ok!(Composer.parse(read(eco, "composer.lock")))
        "rust" -> ok!(Cargo.parse(read(eco, "Cargo.lock")))
      end

    project(graph)
  end

  defp yarn_name(raw) do
    first = raw |> String.split(", ") |> hd()

    case Regex.run(~r/^(@?[^@]+)@/, first) do
      [_, name] -> name
      nil -> first
    end
  end

  defp ok!({:ok, graph}), do: graph
  defp ok!(other), do: flunk("parser did not return a graph: #{inspect(other)}")

  for eco <- ~w(npm python go java php rust) do
    @eco eco

    test "#{eco}: same packages, versions, type, direct flag and edges as atnp" do
      eco = @eco
      want = expected(eco)["dependencies"]
      got = parsed(eco)

      if Map.has_key?(@known_differences, eco) do
        assert got != want, "#{eco} is listed as a known difference but now matches; remove it"
      else
        assert got == want
      end
    end
  end

  describe "known differences where atnp is wrong" do
    test "pnpm v9: the port reads every package, atnp reads only the packages section" do
      atnp = golden("pnpm_v9")["dependencies"]
      {:ok, graph} = Pnpm.parse(read("pnpm_v9", "pnpm-lock.yaml"))
      ours = project(graph)

      assert length(atnp) == 3
      assert length(ours) == 145

      # Everything atnp found is also in the port, with the same identity and direct flag.
      ours_by_id = Map.new(ours, &{{&1["name"], &1["version"]}, &1})

      # Known difference: atnp labels mocha (devDependency) as production, because it
      # does not read the importers section where dev/prod roots are declared. The port
      # keeps the declared type. Any other mismatch is a regression.
      mismatches =
        for a <- atnp,
            o = Map.fetch!(ours_by_id, {a["name"], a["version"]}),
            o["type"] != a["type"],
            do: {a["name"], a["type"], o["type"]}

      assert mismatches == [{"mocha", "production", "development"}]

      for a <- atnp do
        o = Map.fetch!(ours_by_id, {a["name"], a["version"]})
        assert o["direct"] == a["direct"]
      end
    end

    test "yarn classic with ranges: same packages as atnp; direct only for package.json roots" do
      atnp = golden("yarn_classic_ranges")["dependencies"]
      manifest = read("yarn_classic_ranges", "package.json")
      {:ok, graph} = Yarn.parse(read("yarn_classic_ranges", "yarn.lock"), manifest)
      ours = project(graph)

      # atnp keeps the raw yarn header ("ansi-styles@^4.0.0, ansi-styles") as the name.
      # Strip it to the package name before comparing; that part is atnp's bug, not a difference.
      assert Enum.map(ours, &{&1["name"], &1["version"]}) |> Enum.sort() ==
               atnp |> Enum.map(&{yarn_name(&1["name"]), &1["version"]}) |> Enum.sort()

      direct = for d <- ours, d["direct"], do: d["name"]
      assert Enum.sort(direct) == ["express", "lodash", "mocha"]
      assert length(Enum.filter(atnp, & &1["direct"])) == 127
    end
  end

  test "every ecosystem fixture is covered" do
    assert Enum.sort(File.ls!(@fixtures_dir)) ==
             ~w(go java npm php pnpm_v9 python rust yarn_classic_ranges)
  end
end
