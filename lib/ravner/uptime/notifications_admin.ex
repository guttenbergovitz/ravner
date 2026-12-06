defmodule Ravner.Uptime.NotificationsAdmin do
  @moduledoc """
  Administrative CRUD facade for uptime notification policies, groups, and recipients.
  """

  import Ecto.Query

  alias Ravner.Accounts.User
  alias Ravner.Repo
  alias Ravner.Uptime.{NotificationGroup, NotificationPolicy, NotificationRecipient}

  @spec create_global_policy() :: {:ok, NotificationPolicy.t()} | {:error, Ecto.Changeset.t()}
  def create_global_policy do
    Repo.insert(
      %NotificationPolicy{name: "Global Policy", scope: "global", enabled: true},
      on_conflict: :nothing
    )
  end

  @spec create_group(String.t()) :: {:ok, NotificationGroup.t()} | {:error, Ecto.Changeset.t()}
  def create_group(name) do
    %NotificationGroup{}
    |> NotificationGroup.changeset(%{name: name})
    |> Repo.insert()
  end

  @spec add_recipient(map()) :: {:ok, NotificationRecipient.t()} | {:error, Ecto.Changeset.t()}
  def add_recipient(attrs) do
    %NotificationRecipient{}
    |> NotificationRecipient.changeset(attrs)
    |> Repo.insert()
  end

  @spec delete_recipient!(integer() | String.t()) :: NotificationRecipient.t()
  def delete_recipient!(id) do
    Repo.get!(NotificationRecipient, id) |> Repo.delete!()
  end

  @spec delete_group!(integer() | String.t()) :: NotificationGroup.t()
  def delete_group!(id) do
    Repo.get!(NotificationGroup, id) |> Repo.delete!()
  end

  @spec load_admin_data() :: %{
          policies: [NotificationPolicy.t()],
          groups: [NotificationGroup.t()],
          users: [User.t()],
          webhook_recipients: [NotificationRecipient.t()]
        }
  def load_admin_data do
    policies =
      NotificationPolicy
      |> order_by(asc: :scope)
      |> Repo.all()
      |> Repo.preload([:recipients, :domain])

    groups =
      NotificationGroup
      |> order_by(asc: :name)
      |> Repo.all()
      |> Repo.preload(:recipients)

    users =
      User
      |> where(active: true)
      |> order_by(asc: :name)
      |> Repo.all()

    webhook_recipients =
      NotificationRecipient
      |> where([r], not is_nil(r.webhook_url))
      |> order_by(asc: :inserted_at)
      |> Repo.all()
      |> Repo.preload([:policy, :group])

    %{
      policies: policies,
      groups: groups,
      users: users,
      webhook_recipients: webhook_recipients
    }
  end
end
