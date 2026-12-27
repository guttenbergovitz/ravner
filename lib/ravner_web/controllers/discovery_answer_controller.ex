defmodule RavnerWeb.DiscoveryAnswerController do
  @moduledoc """
  Public page behind a one-time link (`Ravner.Inventory.DiscoveryLinks`). Opening it changes
  nothing, because chat programs open links to show a preview.
  """
  use RavnerWeb, :controller

  alias Ravner.Inventory.DiscoveryLinks

  plug :private_page

  def show(conn, %{"token" => token}), do: form(conn, token, nil, %{})

  def create(conn, %{"token" => token} = params) do
    answer = if is_map(params["answer"]), do: params["answer"], else: %{}

    case DiscoveryLinks.answer(token, answer["choice"], answer["comment"]) do
      :ok ->
        render(conn, :done, page_title: "Thank you")

      {:error, :invalid_answer} ->
        error = "Choose an answer. If you are not sure, write what you do know."
        conn |> put_status(:unprocessable_entity) |> form(token, error, answer)

      {:error, :invalid_link} ->
        closed(conn)
    end
  end

  defp form(conn, token, error, answer) do
    case DiscoveryLinks.get(token) do
      nil ->
        closed(conn)

      note ->
        render(conn, :show,
          page_title: "One question",
          note: note,
          token: token,
          error: error,
          choice: text(answer["choice"]),
          comment: text(answer["comment"])
        )
    end
  end

  defp closed(conn) do
    conn |> put_status(:not_found) |> render(:closed, page_title: "Link not active")
  end

  defp text(value) when is_binary(value), do: value
  defp text(_value), do: ""

  defp private_page(conn, _opts) do
    conn
    |> put_resp_header("referrer-policy", "no-referrer")
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("x-robots-tag", "noindex, nofollow")
  end
end
