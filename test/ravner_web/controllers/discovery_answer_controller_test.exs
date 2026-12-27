defmodule RavnerWeb.DiscoveryAnswerControllerTest do
  use RavnerWeb.ConnCase, async: false

  import Ravner.AccountsFixtures

  alias Ravner.{Domains, Inventory, Repo}
  alias Ravner.Inventory.{DiscoveryLinks, DiscoveryNote}

  setup do
    admin = user_fixture(%{role: :admin})
    {:ok, domain} = Domains.create_domain(%{name: "answer.example.com"}, actor: admin)

    {:ok, note} =
      Inventory.record_discovery(
        domain,
        %{"body" => "Agency <b>X</b> built it", "source" => "Marek"},
        actor: admin
      )

    {:ok, token} = DiscoveryLinks.create(note, actor: admin)
    %{admin: admin, note: note, token: token}
  end

  defp stored(note), do: Repo.get!(DiscoveryNote, note.id)
  defp send_answer(conn, token, answer), do: post(conn, ~p"/answer/#{token}", answer: answer)

  test "opening the link shows one question, changes nothing and leaks nothing", ctx do
    conn = get(ctx.conn, ~p"/answer/#{ctx.token}")
    html = html_response(conn, 200)
    assert html =~ "answer.example.com"
    assert html =~ "Agency &lt;b&gt;X&lt;/b&gt; built it"
    refute html =~ "Marek"
    refute html =~ ctx.admin.email

    assert get_resp_header(conn, "referrer-policy") == ["no-referrer"]
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert get_resp_header(conn, "x-robots-tag") == ["noindex, nofollow"]

    assert %{certainty: "assumed", link_answered_at: nil, link_token_hash: hash} =
             stored(ctx.note)

    assert hash == :crypto.hash(:sha256, ctx.token)
  end

  test "yes with a comment is stored once and marked as given by link", ctx do
    answer = %{"choice" => "yes", "comment" => " Ask Ola too "}
    assert ctx.conn |> send_answer(ctx.token, answer) |> html_response(200) =~ "Thank you"

    note = stored(ctx.note)
    assert %{certainty: "confirmed", link_comment: "Ask Ola too", confirmed_by_id: nil} = note
    assert note.link_token_hash == nil
    assert note.confirmed_at == note.link_answered_at

    assert build_conn() |> send_answer(ctx.token, %{"choice" => "no"}) |> html_response(404)
    assert stored(ctx.note).certainty == "confirmed"

    page = build_conn() |> log_in_user(ctx.admin) |> get(~p"/domains/#{note.domain_id}")
    assert html_response(page, 200) =~ "Ask Ola too"
    assert html_response(page, 200) =~ "by link"
  end

  test "no denies it; not sure needs a comment and keeps the question open", ctx do
    for bad <- [%{"choice" => "unsure", "comment" => " "}, %{"choice" => "x"}, %{}, "text"] do
      assert build_conn() |> send_answer(ctx.token, bad) |> html_response(422)
    end

    unsure = %{"choice" => "unsure", "comment" => String.duplicate("a", 2000)}
    assert ctx.conn |> send_answer(ctx.token, unsure) |> html_response(200)
    note = stored(ctx.note)
    assert %{certainty: "assumed", confirmed_at: nil} = note
    assert String.length(note.link_comment) == DiscoveryLinks.max_comment()

    {:ok, token} = DiscoveryLinks.create(note, actor: ctx.admin)
    assert build_conn() |> send_answer(token, %{"choice" => "no"}) |> html_response(200)
    assert stored(note).certainty == "denied"
    assert {:error, :already_answered} = DiscoveryLinks.create(stored(note), actor: ctx.admin)
  end

  test "an expired link, a made-up one and one answered otherwise do not work", ctx do
    assert build_conn() |> get(~p"/answer/made-up") |> html_response(404)

    {:ok, _} = Inventory.confirm_discovery_note(ctx.note, actor: ctx.admin)
    assert build_conn() |> get(~p"/answer/#{ctx.token}") |> html_response(404)

    past = DateTime.utc_now(:second) |> DateTime.add(-1)
    Repo.update_all(DiscoveryNote, set: [certainty: "assumed", link_expires_at: past])
    assert build_conn() |> get(~p"/answer/#{ctx.token}") |> html_response(404)

    assert build_conn()
           |> send_answer(ctx.token, %{"choice" => "yes"})
           |> html_response(404)

    assert stored(ctx.note).certainty == "assumed"
  end

  test "only admins and editors create and withdraw links, not even the source", ctx do
    source = user_fixture(%{role: :project_manager})
    {:ok, person} = Ravner.Accounts.ensure_person_for_user(source, actor: ctx.admin)
    Repo.update_all(DiscoveryNote, set: [source_person_id: person.id])
    note = stored(ctx.note)

    for user <- [source, user_fixture(%{role: :viewer})] do
      assert {:error, :forbidden} = DiscoveryLinks.create(note, actor: user)
      assert {:error, :forbidden} = DiscoveryLinks.revoke(note, actor: user)
    end

    assert build_conn() |> get(~p"/answer/#{ctx.token}") |> html_response(200)
  end
end
