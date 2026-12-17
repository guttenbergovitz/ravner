defmodule Ravner.Scans.Lockfile.NpmTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Graph, Npm}

  @fixture_dir "test/fixtures/lockfiles/npm"

  defp parse!(json) do
    {:ok, graph} = Npm.parse(json)
    graph
  end

  defp summarize(%Graph{nodes: nodes}) do
    nodes
    |> Enum.map(fn {_k, n} ->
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

  describe "parity with angry-turnip (atnp) on test-project" do
    test "nodes, direct flags, dev/prod types and edges match the atnp scan" do
      content = File.read!(Path.join(@fixture_dir, "package-lock.json"))

      expected =
        @fixture_dir |> Path.join("atnp_expected.json") |> File.read!() |> Jason.decode!()

      graph = parse!(content)

      assert summarize(graph) ==
               Enum.sort_by(expected["dependencies"], &{&1["name"], &1["version"]})
    end
  end

  describe "depth" do
    test "direct dependencies are depth 0, their dependencies depth 1" do
      content = File.read!(Path.join(@fixture_dir, "package-lock.json"))
      graph = parse!(content)

      depth = fn name ->
        graph.nodes |> Map.values() |> Enum.find(&(&1.name == name)) |> Map.fetch!(:depth)
      end

      assert depth.("express") == 0
      assert depth.("lodash") == 0
      assert depth.("mocha") == 0
      assert depth.("body-parser") == 1
      assert depth.("debug") == 1
    end
  end

  describe "cycles" do
    test "a dependency cycle terminates and keeps minimum depth" do
      lock = %{
        "lockfileVersion" => 3,
        "packages" => %{
          "" => %{"dependencies" => %{"a" => "1.0.0"}},
          "node_modules/a" => %{"version" => "1.0.0", "dependencies" => %{"b" => "1.0.0"}},
          "node_modules/b" => %{"version" => "1.0.0", "dependencies" => %{"a" => "1.0.0"}}
        }
      }

      graph = parse!(Jason.encode!(lock))

      assert graph.nodes["a@1.0.0"].depth == 0
      assert graph.nodes["b@1.0.0"].depth == 1
      assert graph.nodes["a@1.0.0"].parents == ["b@1.0.0"]
    end
  end

  describe "ambiguity and unresolved" do
    test "a name locked at several versions outside the hierarchy is ambiguous, not silently picked" do
      lock = %{
        "lockfileVersion" => 3,
        "packages" => %{
          "" => %{"dependencies" => %{"x" => "1.0.0"}},
          "node_modules/x" => %{"version" => "1.0.0", "dependencies" => %{"z" => "*"}},
          "node_modules/a/node_modules/z" => %{"version" => "1.0.0"},
          "node_modules/b/node_modules/z" => %{"version" => "2.0.0"}
        }
      }

      graph = parse!(Jason.encode!(lock))

      assert [%{dependency: "z", candidates: candidates}] = graph.ambiguous
      assert candidates == ["z@1.0.0", "z@2.0.0"]
      assert graph.nodes["x@1.0.0"].children == ["z@1.0.0"]
    end

    test "a dependency with no locked package is recorded as unresolved" do
      lock = %{
        "lockfileVersion" => 3,
        "packages" => %{
          "" => %{"dependencies" => %{"x" => "1.0.0"}},
          "node_modules/x" => %{"version" => "1.0.0", "dependencies" => %{"missing" => "*"}}
        }
      }

      graph = parse!(Jason.encode!(lock))

      assert [%{package: "missing"}] = graph.unresolved
    end
  end

  describe "unsupported input" do
    test "lockfile v1 (no packages map) is rejected" do
      assert {:error, msg} = Npm.parse(~s({"lockfileVersion": 1, "dependencies": {}}))
      assert msg =~ "lockfile v1"
    end

    test "invalid JSON is rejected" do
      assert {:error, "invalid package-lock.json"} = Npm.parse("{not json")
    end
  end

  test "limitations state the peer dependency gap explicitly" do
    graph = parse!(~s({"lockfileVersion": 3, "packages": {"": {}}}))
    assert Enum.any?(graph.limitations, &(&1 =~ "peerDependencies"))
  end
end
