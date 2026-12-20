defmodule Ravner.Scans.BodyLimitTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.BodyLimit

  defp get(body) do
    Req.get!("https://body.test/",
      plug: fn conn -> Plug.Conn.send_resp(conn, 200, body) end,
      redirect: false,
      retry: false,
      into: BodyLimit.capped(1_000)
    )
  end

  test "a body larger than the cap is cut at the cap" do
    resp = get(String.duplicate("a", 5_000))

    assert byte_size(resp.body) == 1_000
  end

  test "a body within the cap is returned whole" do
    assert get("hello").body == "hello"
  end
end
