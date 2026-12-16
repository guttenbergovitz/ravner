defmodule RavnerWeb.NavContextTest do
  use ExUnit.Case, async: true

  alias RavnerWeb.NavContext

  test "resolves thematic section and active link by longest prefix" do
    assert NavContext.resolve("/domains/20/security") == {:inventory, "/domains"}
    assert NavContext.resolve("/admin/certificates") == {:operations, "/admin/certificates"}
    assert NavContext.resolve("/admin/settings/sso") == {:integrations, "/admin/settings/sso"}
    assert NavContext.resolve("/admin/settings") == {:integrations, "/admin/settings"}
    assert NavContext.resolve("/ownership/applications/7") == {:ownership, "/ownership/landscape"}
    assert NavContext.resolve("/ownership/brands/3") == {:ownership, "/ownership"}
  end

  test "unknown paths fall back to platform without an active link" do
    assert NavContext.resolve("/nowhere") == {:platform, nil}
    assert NavContext.resolve(nil) == {:platform, nil}
  end

  test "admin-only links are hidden for non-admins" do
    admin = Enum.map(NavContext.visible_links(:operations, true), & &1.label)
    member = Enum.map(NavContext.visible_links(:operations, false), & &1.label)

    assert "SSL certificates" in member
    refute "Breach findings" in member
    assert "Breach findings" in admin
  end
end
