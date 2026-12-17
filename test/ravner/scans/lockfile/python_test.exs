defmodule Ravner.Scans.Lockfile.PythonTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.{Graph, Python}

  @dir "test/fixtures/lockfiles/python"

  defp read(name), do: File.read!(Path.join(@dir, name))

  defp by_name(%Graph{nodes: nodes}, name) do
    nodes |> Map.values() |> Enum.filter(&(&1.name == name))
  end

  describe "requirements.txt" do
    setup do
      {:ok, g} = Python.parse_requirements(read("requirements.txt"))
      {:ok, graph: g}
    end

    test "pinned lines become direct nodes, markers and hashes stripped", %{graph: g} do
      assert (by_name(g, "requests") |> hd()).version == "2.25.0"
      assert (by_name(g, "flask") |> hd()).version == "2.0.1"
      assert (by_name(g, "gunicorn") |> hd()).version == "20.1.0"
      assert Enum.all?(Map.values(g.nodes), & &1.direct)
    end

    test "comment lines are ignored, nothing unresolved", %{graph: g} do
      assert map_size(g.nodes) == 4
      assert g.unresolved == []
    end

    test "states that transitive dependencies need a lock file", %{graph: g} do
      assert Enum.any?(g.limitations, &(&1 =~ "transitive"))
    end

    test "unpinned, URL and option lines are reported" do
      {:ok, g} =
        Python.parse_requirements("""
        requests>=2.0
        git+https://github.com/x/y.git#egg=y
        -r other.txt
        pinned==1.0.0
        """)

      reasons = Enum.map(g.unresolved, & &1.reason)
      assert Enum.any?(reasons, &(&1 =~ "not pinned"))
      assert Enum.any?(reasons, &(&1 =~ "not a registry"))
      assert Enum.any?(reasons, &(&1 =~ "option not supported"))
      assert (by_name(g, "pinned") |> hd()).version == "1.0.0"
    end

    test "PEP 503 names: case and separators are one package" do
      {:ok, g} = Python.parse_requirements("Flask_SQLAlchemy==3.0.0\n")
      assert [%{name: "flask-sqlalchemy"}] = Map.values(g.nodes)
    end
  end

  describe "poetry.lock" do
    test "edges from [package.dependencies], categories from the lock" do
      {:ok, g} = Python.parse_poetry(read("poetry.lock"))

      jinja = by_name(g, "jinja2") |> hd()
      markup = by_name(g, "markupsafe") |> hd()
      black = by_name(g, "black") |> hd()

      assert Graph.key("markupsafe", "1.1.1") in jinja.children
      assert markup.depth == 1
      assert black.type == :development
      assert jinja.type == :production
    end

    test "without pyproject, unreferenced packages are roots and that is noted" do
      {:ok, g} = Python.parse_poetry(read("poetry.lock"))

      assert (by_name(g, "jinja2") |> hd()).direct
      refute (by_name(g, "markupsafe") |> hd()).direct
      assert Enum.any?(g.limitations, &(&1 =~ "inferred"))
    end

    test "with pyproject deps, those are the roots" do
      {:ok, g} =
        Python.parse_poetry(read("poetry.lock"), %{"jinja2" => "^2.11", "black" => "^20.8b1"})

      assert (by_name(g, "jinja2") |> hd()).direct
      assert (by_name(g, "black") |> hd()).direct
    end

    test "the python interpreter constraint is skipped and counted" do
      lock = """
      [[package]]
      name = "a"
      version = "1.0.0"
      category = "main"

      [package.dependencies]
      python = ">=3.8"
      """

      {:ok, g} = Python.parse_poetry(lock)
      assert g.unresolved == []
      assert Enum.any?(g.limitations, &(&1 =~ "python interpreter"))
    end
  end

  describe "uv.lock (real, uv 0.x generated)" do
    setup do
      {:ok, g} = Python.parse_uv(read("uv-real/uv.lock"))
      {:ok, graph: g}
    end

    test "the project entry is not a node; 18 locked packages are", %{graph: g} do
      assert map_size(g.nodes) == 18
      assert by_name(g, "fx") == []
    end

    test "project dependencies are roots and dev-group packages are development", %{graph: g} do
      assert (by_name(g, "requests") |> hd()).direct
      assert (by_name(g, "flask") |> hd()).direct

      pytest = by_name(g, "pytest") |> hd()
      assert pytest.direct
      assert pytest.type == :development
    end

    test "transitive edges are present and packages are attributed", %{graph: g} do
      requests = by_name(g, "requests") |> hd()
      urllib3 = by_name(g, "urllib3") |> hd()

      assert Graph.key("urllib3", urllib3.version) in requests.children
      assert urllib3.depth == 1
    end

    test "no unresolved references; every package reachable from a root", %{graph: g} do
      assert g.unresolved == []
      orphans = g.nodes |> Map.values() |> Enum.reject(&(&1.direct or &1.parents != []))
      assert orphans == []
    end
  end

  describe "uv.lock (hand-written, dev flag)" do
    test "a package flagged dev = true is development" do
      lock = """
      version = 1

      [[package]]
      name = "pytest"
      version = "6.2.2"
      dev = true
      """

      {:ok, g} = Python.parse_uv(lock)
      assert (by_name(g, "pytest") |> hd()).type == :development
    end

    test "content without packages is rejected" do
      assert {:error, _} = Python.parse_uv("version = 1\n")
    end
  end

  describe "Pipfile.lock" do
    test "default and develop sections, pinned versions, no edges" do
      {:ok, g} = Python.parse_pipfile_lock(read("Pipfile.lock"))

      assert (by_name(g, "django") |> hd()).version == "3.2.0"
      assert (by_name(g, "flake8") |> hd()).type == :development
      assert Enum.all?(Map.values(g.nodes), &(&1.children == []))
      assert Enum.any?(g.limitations, &(&1 =~ "Pipfile"))
    end

    test "invalid JSON is rejected" do
      assert {:error, _} = Python.parse_pipfile_lock("nope")
    end
  end
end
