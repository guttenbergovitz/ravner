defmodule Ravner.Accounts.MasqueradeSession do
  @moduledoc """
  Audit record of an administrator masquerading as another user.

  A row is written when masquerade starts and closed when the administrator
  switches back. Rows are never deleted.
  """
  use Ecto.Schema

  import Ecto.Query

  alias Ravner.Accounts.User
  alias Ravner.Repo

  schema "masquerade_sessions" do
    belongs_to :admin_user, User
    belongs_to :target_user, User

    field :started_at, :utc_datetime
    field :ended_at, :utc_datetime
    field :ip_address, :string

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @type t :: %__MODULE__{}

  @spec record_start(User.t(), User.t(), String.t() | nil) :: {:ok, t()} | {:error, term()}
  def record_start(%User{id: admin_id}, %User{id: target_id}, ip) do
    %__MODULE__{}
    |> Ecto.Changeset.change(
      admin_user_id: admin_id,
      target_user_id: target_id,
      started_at: now(),
      ip_address: ip
    )
    |> Repo.insert()
  end

  @spec record_end(integer()) :: non_neg_integer()
  def record_end(admin_id) do
    {count, _} =
      from(s in __MODULE__, where: s.admin_user_id == ^admin_id and is_nil(s.ended_at))
      |> Repo.update_all(set: [ended_at: now()])

    count
  end

  defp now, do: DateTime.utc_now(:second)
end
