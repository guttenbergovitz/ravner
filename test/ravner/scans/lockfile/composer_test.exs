defmodule Ravner.Scans.Lockfile.ComposerTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Composer, Graph}

  @dir "test/fixtures/lockfiles/composer"

  defp load(manifest?) do
    lock = File.read!(Path.join(@dir, "composer.lock"))

    manifest =
      if manifest?, do: @dir |> Path.join("composer.json") |> File.read!() |> Jason.decode!()

    {:ok, g} = Composer.parse(lock, manifest)
    g
  end

  defp by_name(%Graph{nodes: nodes}, name) do
    nodes |> Map.values() |> Enum.filter(&(&1.name == name))
  end

  describe "with composer.json" do
    setup do
      {:ok, graph: load(true)}
    end

    test "packages and packages-dev are nodes with their scope", %{graph: g} do
      assert map_size(g.nodes) == 3
      assert (by_name(g, "guzzlehttp/guzzle") |> hd()).type == :production
      assert (by_name(g, "phpunit/phpunit") |> hd()).type == :development
    end

    test "require and require-dev are the direct roots", %{graph: g} do
      guzzle = by_name(g, "guzzlehttp/guzzle") |> hd()
      phpunit = by_name(g, "phpunit/phpunit") |> hd()
      promises = by_name(g, "guzzlehttp/promises") |> hd()

      assert guzzle.direct
      assert phpunit.direct
      refute promises.direct
      assert promises.depth == 1
    end

    test "every package is reachable from a root and nothing unresolved", %{graph: g} do
      assert g.unresolved == []
      orphans = g.nodes |> Map.values() |> Enum.reject(&(&1.direct or &1.parents != []))
      assert orphans == []
    end
  end

  describe "without composer.json" do
    test "unreferenced packages are inferred direct and the limitation says so" do
      g = load(false)

      assert (by_name(g, "guzzlehttp/guzzle") |> hd()).direct
      refute (by_name(g, "guzzlehttp/promises") |> hd()).direct
      assert Enum.any?(g.limitations, &(&1 =~ "inferred"))
    end
  end

  describe "robustness" do
    test "platform requirements are not nodes and are counted" do
      lock =
        ~s({"packages": [{"name": "a/a", "version": "1.0.0", "require": {"php": ">=8.1", "ext-json": "*", "lib-curl": "*"}}]})

      {:ok, g} = Composer.parse(lock, nil)
      assert map_size(g.nodes) == 1
      assert g.unresolved == []
      assert Enum.any?(g.limitations, &(&1 =~ "3 platform requirements"))
    end

    test "a require with no locked package is reported, not dropped" do
      lock =
        ~s({"packages": [{"name": "a/a", "version": "1.0.0", "require": {"b/missing": "^1.0"}}]})

      {:ok, g} = Composer.parse(lock, nil)
      assert [%{package: "b/missing"}] = g.unresolved
    end

    test "a file that is not composer.lock is rejected" do
      assert {:error, _} = Composer.parse(~s({"name": "x"}), nil)
      assert {:error, _} = Composer.parse("not json", nil)
    end
  end
end
