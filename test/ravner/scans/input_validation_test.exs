defmodule Ravner.Scans.InputValidationTest do
  use ExUnit.Case, async: true

  alias Ravner.Integrations.VCS.GitLab
  alias Ravner.Scans

  describe "subdomain names" do
    test "a full name inside the parent zone is kept" do
      assert Scans.normalize_subdomain("api.example.com", "example.com") ==
               {:ok, "api.example.com"}
    end

    test "a bare label is joined to the parent" do
      assert Scans.normalize_subdomain("mail", "example.com") == {:ok, "mail.example.com"}
    end

    test "a name in another zone is dropped, not re-rooted under the parent" do
      assert Scans.normalize_subdomain("evil.org", "example.com") == :error
    end

    test "wildcards are stripped to the base name" do
      assert Scans.normalize_subdomain("*.example.com", "example.com") == {:ok, "example.com"}
    end

    test "names with invalid characters or flag-like values are dropped" do
      assert Scans.normalize_subdomain("-json", "example.com") == :error
      assert Scans.normalize_subdomain("a b.example.com", "example.com") == :error
      assert Scans.normalize_subdomain("a_b.example.com", "example.com") == :error
    end

    test "overlong labels are dropped" do
      long = String.duplicate("a", 64) <> ".example.com"
      assert Scans.normalize_subdomain(long, "example.com") == :error
    end
  end

  describe "hostnames for tools" do
    test "a plain hostname is valid" do
      assert Scans.valid_hostname?("example.com")
      assert Scans.valid_hostname?("a-b.example.co.uk")
    end

    test "a flag-like or single-label value is not a hostname" do
      refute Scans.valid_hostname?("-json")
      refute Scans.valid_hostname?("localhost")
      refute Scans.valid_hostname?("")
    end
  end

  describe "GitLab base_url" do
    test "an https URL is kept, without the trailing slash" do
      assert GitLab.safe_base_url("https://git.example.com/api/v4/") ==
               "https://git.example.com/api/v4"
    end

    test "plain http falls back to the default, so the token is never sent in clear" do
      assert GitLab.safe_base_url("http://git.example.com/api/v4") == "https://gitlab.com/api/v4"
    end

    test "credentials in the URL fall back to the default" do
      assert GitLab.safe_base_url("https://user:pw@git.example.com") ==
               "https://gitlab.com/api/v4"
    end

    test "a query string falls back to the default" do
      assert GitLab.safe_base_url("https://git.example.com/?x=1") == "https://gitlab.com/api/v4"
    end

    test "no value uses the default" do
      assert GitLab.safe_base_url(nil) == "https://gitlab.com/api/v4"
    end
  end
end
