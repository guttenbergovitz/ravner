defmodule RavnerWeb.EndpointTest do
  use ExUnit.Case, async: true

  import Plug.Test, only: [conn: 2]

  alias RavnerWeb.Endpoint

  test "addresses that carry a token stay out of the request log" do
    paths =
      for %{path: path} <- Phoenix.Router.routes(RavnerWeb.Router),
          String.contains?(path, ":token"),
          uniq: true,
          do: String.replace(path, ":token", "secret")

    assert "/users/invite/secret" in paths
    for path <- paths, do: assert({path, Endpoint.log_level(conn(:get, path))} == {path, false})
  end

  test "other requests are logged, also the forms next to those addresses" do
    for path <- ["/", "/domains/1", "/users/log-in", "/users/reset-password", "/users/settings"] do
      assert {path, Endpoint.log_level(conn(:get, path))} == {path, :info}
    end
  end
end
