defmodule Ravner.Scans.ExternalRedirectTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans
  alias Ravner.Scans.TlsHeaderAudit

  # Two-part public suffixes: two sites under .com.pl are different sites.
  test "two sites under the same two-part public suffix are external to each other" do
    assert Scans.external_redirect?("foo.com.pl", "https://bar.com.pl/")
    refute Scans.external_redirect?("foo.com.pl", "https://www.foo.com.pl/login")
  end

  # A host whose headers cannot be fetched has unknown headers, not missing ones.
  test "unfetchable headers are an incomplete audit, not missing or clean headers" do
    assert {:error, "response headers unavailable"} =
             TlsHeaderAudit.audit("unreachable.example.test",
               headers: nil,
               skip_tls: true,
               final_url: "https://unreachable.example.test"
             )
  end
end
