defmodule Ravner.Scans.Lockfile.HexTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.Lockfile.Hex

  @mix_lock """
  %{
    "jason": {:hex, :jason, "1.4.1", "af1e8d8e7c3b5f1b5f6b3c5d", [:mix], [], "hexpm", "abc"},
    "plug": {:hex, :plug, "1.15.3", "def", [:mix], [], "hexpm", "xyz"},
  }
  """

  test "parses every Hex entry as a production package" do
    assert {:ok, graph} = Hex.parse(@mix_lock)
    assert Map.keys(graph.nodes) |> Enum.sort() == ["jason@1.4.1", "plug@1.15.3"]
    assert graph.nodes["jason@1.4.1"].type == :production
  end

  test "records the missing direct/dev information as a limitation, so the policy floors to REVIEW" do
    {:ok, graph} = Hex.parse(@mix_lock)
    assert [limitation] = graph.limitations
    assert limitation =~ "does not record direct or development-only"
  end

  test "rejects content that is not a mix.lock" do
    assert {:error, _} = Hex.parse("version = 1\n")
  end
end
