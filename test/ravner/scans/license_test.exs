defmodule Ravner.Scans.LicenseTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.License

  describe "classify/1 single licenses" do
    test "permissive ids" do
      for id <- ["MIT", "Apache-2.0", "BSD-3-Clause", "ISC", "0BSD", "CC0-1.0", "Unlicense"] do
        assert {:permissive, []} == License.classify(id), id
      end
    end

    test "copyleft ids, including versioned and deprecated forms" do
      for id <- [
            "GPL-3.0",
            "GPL-2.0-only",
            "GPL-3.0-or-later",
            "AGPL-3.0-only",
            "LGPL-2.1",
            "MPL-2.0",
            "EPL-2.0",
            "EUPL-1.2",
            "CC-BY-SA-4.0"
          ] do
        assert {:copyleft, []} == License.classify(id), id
      end
    end

    test "unknown is declared but not recognised, and reported" do
      assert {:unknown, ["CustomNonStandard"]} == License.classify("CustomNonStandard")
    end

    test "nothing declared is missing, not unknown" do
      assert {:missing, []} == License.classify(nil)
      assert {:missing, []} == License.classify("   ")
    end

    test "case is ignored" do
      assert {:permissive, []} == License.classify("mit")
    end
  end

  describe "classify/1 SPDX expressions" do
    test "AND takes the most restrictive term (atnp reports this as permissive)" do
      assert {:copyleft, []} == License.classify("GPL-3.0 AND MIT")
    end

    test "AND with an unknown term is unknown" do
      assert {:unknown, ["Foo"]} == License.classify("MIT AND Foo")
    end

    test "OR takes the most permissive choice" do
      assert {:permissive, []} == License.classify("GPL-2.0-only OR MIT")
      assert {:permissive, []} == License.classify("MIT OR Apache-2.0")
    end

    test "OR of copyleft options is copyleft" do
      assert {:copyleft, []} == License.classify("GPL-2.0 OR GPL-3.0")
    end

    test "precedence: AND binds tighter than OR, parentheses override" do
      assert {:permissive, []} == License.classify("MIT OR GPL-3.0 AND Apache-2.0")
      assert {:copyleft, []} == License.classify("(MIT OR Apache-2.0) AND GPL-3.0")
    end

    test "WITH drops the exception and keeps the base license" do
      assert {:copyleft, []} == License.classify("GPL-2.0-only WITH Classpath-exception-2.0")
    end

    test "malformed expression is unknown, not a crash" do
      assert {:unknown, _} = License.classify("(MIT AND")
      assert {:unknown, _} = License.classify("MIT ))")
    end
  end

  describe "from_npm_lock/1" do
    test "reads name from entry or key, keeps string, array and object forms" do
      lock = %{
        "packages" => %{
          "" => %{"name" => "root", "version" => "1.0.0"},
          "node_modules/lodash" => %{"version" => "4.17.21", "license" => "MIT"},
          "node_modules/dual" => %{
            "name" => "dual",
            "version" => "2.0.0",
            "license" => ["MIT", "Apache-2.0"]
          },
          "node_modules/old/node_modules/gplib" => %{
            "version" => "1.2.3",
            "license" => %{"type" => "GPL-3.0-only"}
          },
          "node_modules/nolic" => %{"version" => "0.1.0"}
        }
      }

      comps = License.from_npm_lock(lock)
      by_name = Map.new(comps, &{&1.name, &1})

      refute Map.has_key?(by_name, "root")
      assert by_name["lodash"].license == "MIT"
      assert by_name["dual"].license == "MIT OR Apache-2.0"
      assert by_name["gplib"].license == "GPL-3.0-only"
      assert by_name["nolic"].license == nil
    end
  end

  describe "from_composer_lock/1" do
    test "strips the v prefix and includes dev packages" do
      lock = %{
        "packages" => [
          %{"name" => "monolog/monolog", "version" => "v3.5.0", "license" => ["MIT"]}
        ],
        "packages-dev" => [
          %{"name" => "phpunit/phpunit", "version" => "10.5.0", "license" => ["BSD-3-Clause"]}
        ]
      }

      assert [%{name: "monolog/monolog", version: "3.5.0"}, %{name: "phpunit/phpunit"}] =
               License.from_composer_lock(lock)
    end
  end

  describe "analyze/1 and summary/1" do
    test "sorts and counts, including the missing category" do
      comps = [
        %{name: "z", version: "1", license: "GPL-3.0"},
        %{name: "a", version: "1", license: "MIT"},
        %{name: "m", version: "1", license: nil},
        %{name: "u", version: "1", license: "Weird"}
      ]

      findings = License.analyze(comps)
      assert Enum.map(findings, & &1.name) == ["a", "m", "u", "z"]
      assert License.summary(findings) == %{permissive: 1, copyleft: 1, unknown: 1, missing: 1}
    end
  end
end
