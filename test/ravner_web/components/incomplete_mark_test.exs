defmodule RavnerWeb.Components.IncompleteMarkTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias RavnerWeb.DomainComponents

  test "renders nothing when the data is complete" do
    html = render_component(&DomainComponents.incomplete_mark/1, incomplete: false, coverage: 1.0)
    refute html =~ "*"
    refute html =~ "incomplete data"
  end

  test "renders an asterisk with the coverage percentage when incomplete" do
    html = render_component(&DomainComponents.incomplete_mark/1, incomplete: true, coverage: 0.67)
    assert html =~ ~r/>\s*\*\s*</
    assert html =~ "Incomplete data: coverage 67%"
  end

  test "a missing coverage value reads as 0%, not as complete" do
    html = render_component(&DomainComponents.incomplete_mark/1, incomplete: true, coverage: nil)
    assert html =~ "coverage 0%"
  end

  test "the tooltip names the gaps when given" do
    html =
      render_component(&DomainComponents.incomplete_mark/1,
        incomplete: true,
        coverage: 0.5,
        gaps: ["cve: unverified (no technologies detected)"]
      )

    assert html =~ "cve: unverified (no technologies detected)"
  end
end
