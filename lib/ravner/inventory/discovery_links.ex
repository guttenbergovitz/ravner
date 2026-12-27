defmodule Ravner.Inventory.DiscoveryLinks do
  @moduledoc """
  One-time links that let somebody without an account answer one discovery note.

  The link is the only proof, so an answer given this way is marked as such and never as a
  user's. Only a hash of the token is stored, a new link replaces the old one, and the link
  stops working once it is used, revoked, expired or the note is answered otherwise.
  """

  import Ecto.Query

  alias Ravner.Governance.AshRunner
  alias Ravner.Inventory.DiscoveryNote
  alias Ravner.Repo

  @valid_days 14
  @max_comment 1000

  @spec valid_days() :: pos_integer()
  def valid_days, do: @valid_days

  @spec max_comment() :: pos_integer()
  def max_comment, do: @max_comment

  @doc "Returns the token. It cannot be read again later."
  @spec create(DiscoveryNote.t(), keyword()) :: {:ok, String.t()} | {:error, term()}
  def create(note, opts \\ [])

  def create(%DiscoveryNote{certainty: "assumed"} = note, opts) do
    token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    expires_at = DateTime.utc_now(:second) |> DateTime.add(@valid_days, :day)

    with {:ok, _} <- set(note, hash(token), expires_at, opts), do: {:ok, token}
  end

  def create(%DiscoveryNote{}, _opts), do: {:error, :already_answered}

  @spec revoke(DiscoveryNote.t(), keyword()) :: {:ok, DiscoveryNote.t()} | {:error, term()}
  def revoke(%DiscoveryNote{} = note, opts \\ []), do: set(note, nil, nil, opts)

  @doc "The note behind an open link, with its domain."
  @spec get(term()) :: DiscoveryNote.t() | nil
  def get(token) when is_binary(token) do
    case token |> open() |> Repo.one() do
      nil -> nil
      note -> Ash.load!(note, [:domain], AshRunner.auth_opts())
    end
  end

  def get(_token), do: nil

  @doc """
  Stores the answer: `"yes"`, `"no"` or `"unsure"`, which needs a comment. One statement
  checks and uses up the link, so it cannot be answered twice.
  """
  @spec answer(term(), term(), term()) :: :ok | {:error, :invalid_link | :invalid_answer}
  def answer(token, answer, comment) when is_binary(token) do
    now = DateTime.utc_now(:second)
    comment = clean(comment)

    case changes(answer, comment, now) do
      nil ->
        {:error, :invalid_answer}

      changes ->
        always = [
          link_token_hash: nil,
          link_expires_at: nil,
          link_answered_at: now,
          link_comment: comment,
          updated_at: now
        ]

        case token |> open() |> Repo.update_all(set: always ++ changes) do
          {1, _} -> :ok
          {0, _} -> {:error, :invalid_link}
        end
    end
  end

  def answer(_token, _answer, _comment), do: {:error, :invalid_link}

  defp changes("yes", _comment, now), do: [certainty: "confirmed", confirmed_at: now]
  defp changes("no", _comment, now), do: [certainty: "denied", confirmed_at: now]
  defp changes("unsure", comment, _now) when comment != nil, do: []
  defp changes(_answer, _comment, _now), do: nil

  defp open(token) do
    now = DateTime.utc_now(:second)

    from n in DiscoveryNote,
      where:
        n.link_token_hash == ^hash(token) and n.link_expires_at > ^now and
          n.certainty == "assumed"
  end

  defp set(note, hash, expires_at, opts) do
    note
    |> Ash.Changeset.for_update(
      :set_link,
      %{link_token_hash: hash, link_expires_at: expires_at},
      actor: Keyword.get(opts, :actor)
    )
    |> Ash.update()
    |> case do
      {:error, %Ash.Error.Forbidden{}} -> {:error, :forbidden}
      result -> result
    end
  end

  defp hash(token), do: :crypto.hash(:sha256, token)

  defp clean(comment) when is_binary(comment) do
    case comment |> String.replace("\0", "") |> String.trim() |> String.slice(0, @max_comment) do
      "" -> nil
      text -> text
    end
  end

  defp clean(_comment), do: nil
end
