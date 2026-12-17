defmodule Ravner.Scans.Lockfile.CargoTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Cargo, Graph}

  @base "test/fixtures/lockfiles/cargo"

  defp load(path) do
    {:ok, g} = Cargo.parse(File.read!(Path.join(@base, path)))
    g
  end

  defp by_name(%Graph{nodes: nodes}, name) do
    nodes |> Map.values() |> Enum.filter(&(&1.name == name))
  end

  describe "real Cargo.lock (cargo 1.x generated, workspace package fx with serde_json and tokio)" do
    setup do
      {:ok, graph: load("real/Cargo.lock")}
    end

    test "the workspace package is not a node; 13 registry packages are", %{graph: g} do
      assert map_size(g.nodes) == 13
      assert by_name(g, "fx") == []
    end

    test "workspace dependencies are the direct roots", %{graph: g} do
      direct =
        g.nodes |> Map.values() |> Enum.filter(& &1.direct) |> Enum.map(& &1.name) |> Enum.sort()

      assert "serde_json" in direct
      assert "tokio" in direct
      assert length(direct) == 2
    end

    test "transitive packages are attributed with edges and depth", %{graph: g} do
      serde = by_name(g, "serde_json") |> hd()
      assert serde.children != []

      Enum.each(serde.children, fn k ->
        child = g.nodes[k]
        assert child.depth == 1
        refute child.direct
      end)
    end

    test "no unresolved references and every package reachable from a root", %{graph: g} do
      assert g.unresolved == []
      orphans = g.nodes |> Map.values() |> Enum.reject(&(&1.direct or &1.parents != []))
      assert orphans == []
    end

    test "limitations state the missing dev distinction", %{graph: g} do
      assert Enum.any?(g.limitations, &(&1 =~ "no normal/dev distinction"))
    end
  end

  describe "hand-written v3 lock without a workspace package" do
    test "roots are inferred from unreferenced packages, and that is noted" do
      g = load("Cargo.lock")

      tokio = by_name(g, "tokio") |> hd()
      bytes = by_name(g, "bytes") |> hd()

      assert tokio.direct
      refute bytes.direct
      assert Enum.any?(g.limitations, &(&1 =~ "inferred"))
    end
  end

  describe "robustness" do
    test "a dependency naming a version that is not locked is reported" do
      lock = """
      version = 3

      [[package]]
      name = "a"
      version = "1.0.0"
      source = "registry+https://github.com/rust-lang/crates.io-index"
      dependencies = [
       "b 9.9.9",
      ]

      [[package]]
      name = "b"
      version = "1.0.0"
      source = "registry+https://github.com/rust-lang/crates.io-index"
      """

      {:ok, g} = Cargo.parse(lock)
      assert [%{package: "b"}] = g.unresolved
    end

    test "a bare name locked at two versions is ambiguous, not silent" do
      lock = """
      [[package]]
      name = "top"
      version = "1.0.0"
      source = "registry+https://github.com/rust-lang/crates.io-index"
      dependencies = [
       "dup",
      ]

      [[package]]
      name = "dup"
      version = "1.0.0"
      source = "registry+https://github.com/rust-lang/crates.io-index"

      [[package]]
      name = "dup"
      version = "2.0.0"
      source = "registry+https://github.com/rust-lang/crates.io-index"
      """

      {:ok, g} = Cargo.parse(lock)
      assert [%{dependency: "dup", candidates: [_, _]}] = g.ambiguous
    end

    test "a dependency with a source suffix is read by name and version" do
      lock = """
      [[package]]
      name = "top"
      version = "1.0.0"
      source = "registry+https://github.com/rust-lang/crates.io-index"
      dependencies = [
       "dup 2.0.0 (registry+https://github.com/rust-lang/crates.io-index)",
      ]

      [[package]]
      name = "dup"
      version = "1.0.0"
      source = "registry+https://github.com/rust-lang/crates.io-index"

      [[package]]
      name = "dup"
      version = "2.0.0"
      source = "registry+https://github.com/rust-lang/crates.io-index"
      """

      {:ok, g} = Cargo.parse(lock)
      assert g.ambiguous == []
      assert g.nodes["dup@2.0.0"].parents == ["top@1.0.0"]
    end

    test "content without [[package]] is rejected" do
      assert {:error, _} = Cargo.parse("version = 3\n")
    end
  end
end
