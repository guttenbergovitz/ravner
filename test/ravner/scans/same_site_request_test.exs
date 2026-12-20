defmodule Ravner.Scans.SameSiteRequestTest do
  use ExUnit.Case, async: true

  alias Ravner.Scans.SameSiteRequest

  defp redirect_to(location) do
    fn conn ->
      conn
      |> Plug.Conn.put_resp_header("location", location)
      |> Plug.Conn.send_resp(302, "")
    end
  end

  test "a redirect that leaves the scanned site is not followed" do
    plug = redirect_to("https://other-owner.test/landing")

    assert {:error, {:external_redirect, "other-owner.test"}} =
             SameSiteRequest.request(:get, "https://example.test/", plug: plug)
  end

  test "a redirect within the same site is followed and reports the final url" do
    plug = fn conn ->
      case conn.request_path do
        "/" ->
          conn
          |> Plug.Conn.put_resp_header("location", "/login")
          |> Plug.Conn.send_resp(301, "")

        _ ->
          Plug.Conn.send_resp(conn, 200, "ok")
      end
    end

    assert {:ok, %Req.Response{status: 200}, "https://example.test/login"} =
             SameSiteRequest.request(:get, "https://example.test/", plug: plug)
  end

  test "a redirect loop stops after a bounded number of hops" do
    plug = redirect_to("/again")

    assert {:error, :too_many_redirects} =
             SameSiteRequest.request(:get, "https://example.test/", plug: plug)
  end
end
