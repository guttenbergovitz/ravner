defmodule Ravner.Accounts.Invites do
  @moduledoc """
  Sub-context for time-limited user invitations, acceptance, and automatic
  governance person/role provisioning.

  Delegated from `Ravner.Accounts`.
  """

  require Logger

  import Ecto.Query

  alias Ravner.Accounts
  alias Ravner.Accounts.{User, UserInviteResource, UserResource}
  alias Ravner.Governance.AshRunner
  alias Ravner.Repo

  @invite_ttl_hours 48

  @spec create_invite(map(), integer(), keyword()) ::
          {:ok, UserInviteResource.t()} | {:error, term()}
  def create_invite(attrs, invited_by_id, opts \\ []) do
    actor = Keyword.get(opts, :actor, AshRunner.system_actor())
    token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    expires_at = DateTime.add(DateTime.utc_now(:second), @invite_ttl_hours * 3600, :second)

    changeset =
      %UserInviteResource{}
      |> UserInviteResource.changeset(
        Map.merge(attrs, %{
          "token" => token,
          "invited_by_id" => invited_by_id,
          "expires_at" => expires_at
        })
      )
      |> Ecto.Changeset.put_change(:token, token)

    if changeset.valid? do
      invite = Ecto.Changeset.apply_changes(changeset)

      ash_attrs = %{
        token: invite.token,
        email: invite.email,
        role: invite.role,
        name: invite.name,
        invited_by_id: invite.invited_by_id,
        target_brand_id: invite.target_brand_id,
        target_organization_id: invite.target_organization_id,
        target_project_id: invite.target_project_id,
        supervisor_id: invite.supervisor_id,
        expires_at: invite.expires_at
      }

      case UserInviteResource
           |> Ash.Changeset.for_create(:create, ash_attrs, actor: actor)
           |> Ash.create() do
        {:ok, created} -> {:ok, created}
        {:error, _} -> {:error, changeset}
      end
    else
      {:error, changeset}
    end
  end

  @spec get_valid_invite(String.t()) :: UserInviteResource.t() | nil
  def get_valid_invite(token) when is_binary(token) do
    trimmed = String.trim(token)
    now = DateTime.utc_now(:second)

    Repo.one(
      from i in UserInviteResource,
        where: i.token == ^trimmed and is_nil(i.accepted_at) and i.expires_at > ^now
    )
  end

  def get_valid_invite(_), do: nil

  @spec accept_invite(UserInviteResource.t(), String.t()) :: {:ok, User.t()} | {:error, term()}
  def accept_invite(%UserInviteResource{} = invite, password) do
    Repo.transaction(fn ->
      changeset =
        %User{}
        |> User.admin_changeset(
          %{
            "email" => invite.email,
            "name" => invite.name,
            "role" => Atom.to_string(invite.role),
            "supervisor_id" => invite.supervisor_id
          },
          validate_unique: true
        )
        |> User.password_changeset(%{"password" => password, "password_confirmation" => password})
        |> User.confirm_changeset()

      if not changeset.valid? do
        Repo.rollback(changeset)
      end

      user = Ecto.Changeset.apply_changes(changeset)

      case create_user_via_ash(
             %{
               email: user.email,
               hashed_password: user.hashed_password,
               confirmed_at: user.confirmed_at,
               role: user.role,
               name: user.name,
               active: user.active,
               supervisor_id: user.supervisor_id
             },
             changeset,
             AshRunner.system_actor()
           ) do
        {:ok, created_user} ->
          link_or_create_person_for_invited_user(created_user, invite)

          {:ok, _invite} =
            invite
            |> Ash.Changeset.for_update(
              :accept,
              %{accepted_at: DateTime.utc_now(:second)},
              actor: AshRunner.system_actor()
            )
            |> Ash.update()

          created_user

        {:error, reason} ->
          Repo.rollback(reason)
      end
    end)
  end

  @spec list_invites() :: [UserInviteResource.t()]
  def list_invites do
    UserInviteResource
    |> Ash.Query.sort(inserted_at: :desc)
    |> Ash.Query.load(:invited_by)
    |> Ash.read!(actor: AshRunner.system_actor())
  end

  defp create_user_via_ash(attrs, fallback_changeset, actor) do
    case UserResource |> Ash.Changeset.for_create(:create, attrs, actor: actor) |> Ash.create() do
      {:ok, created} ->
        {:ok, Repo.get!(User, created.id)}

      {:error, %Ash.Error.Forbidden{} = err} ->
        Logger.error("Ash Forbidden on user create: #{inspect(err)}, actor: #{inspect(actor)}")
        {:error, :forbidden}

      {:error, err} ->
        Logger.error("Ash error on user create: #{inspect(err)}")
        {:error, Ravner.AshErrorHelpers.to_ecto_changeset(err, fallback_changeset)}
    end
  end

  defp link_or_create_person_for_invited_user(created_user, invite) do
    extra_attrs =
      if invite.target_organization_id,
        do: %{organization_id: invite.target_organization_id},
        else: %{}

    admin_actor = %User{role: :admin}

    case Accounts.sync_person_for_user(created_user, extra_attrs) do
      {:ok, person} ->
        maybe_assign_invited_brand_manager(invite, person, admin_actor)
        maybe_assign_invited_org_manager(invite, person, admin_actor)
        maybe_assign_invited_project_role(invite, person, admin_actor)
        :ok

      _ ->
        :ok
    end
  rescue
    _ -> :ok
  end

  defp maybe_assign_invited_brand_manager(
         %{target_brand_id: brand_id, role: :brand_manager},
         person,
         admin_actor
       )
       when not is_nil(brand_id) do
    case Repo.get(Ravner.Inventory.Brand, brand_id) do
      %Ravner.Inventory.Brand{brand_manager_id: nil} = b ->
        Ravner.Inventory.assign_brand_manager(b, person.id, actor: admin_actor)

      _ ->
        :ok
    end
  end

  defp maybe_assign_invited_brand_manager(_invite, _person, _admin_actor), do: :ok

  defp maybe_assign_invited_org_manager(
         %{target_organization_id: org_id, role: :organization_manager},
         person,
         admin_actor
       )
       when not is_nil(org_id) do
    case Repo.get(Ravner.Inventory.Organization, org_id) do
      %Ravner.Inventory.Organization{manager_id: nil} = o ->
        Ravner.Inventory.assign_organization_manager(o, person.id, actor: admin_actor)

      _ ->
        :ok
    end
  end

  defp maybe_assign_invited_org_manager(_invite, _person, _admin_actor), do: :ok

  defp maybe_assign_invited_project_role(%{target_project_id: nil}, _person, _admin_actor),
    do: :ok

  defp maybe_assign_invited_project_role(invite, person, admin_actor) do
    assign_project_leadership_from_invite(invite, person, admin_actor)
    ensure_project_role_from_invite(invite, person, admin_actor)
  end

  defp assign_project_leadership_from_invite(
         %{target_project_id: project_id, role: :project_manager},
         person,
         admin_actor
       ) do
    case Repo.get(Ravner.Inventory.Project, project_id) do
      %Ravner.Inventory.Project{project_manager_id: nil} = p ->
        Ravner.Inventory.update_project(p, %{project_manager_id: person.id}, actor: admin_actor)

      _ ->
        :ok
    end
  end

  defp assign_project_leadership_from_invite(
         %{target_project_id: project_id, role: :product_owner},
         person,
         admin_actor
       ) do
    case Repo.get(Ravner.Inventory.Project, project_id) do
      %Ravner.Inventory.Project{product_owner_id: nil} = p ->
        Ravner.Inventory.update_project(p, %{product_owner_id: person.id}, actor: admin_actor)

      _ ->
        :ok
    end
  end

  defp assign_project_leadership_from_invite(_invite, _person, _admin_actor), do: :ok

  defp ensure_project_role_from_invite(invite, person, admin_actor)
       when invite.role in [:project_manager, :product_owner] do
    role_str = if invite.role == :project_manager, do: "pm", else: "po"

    existing_role =
      Repo.one(
        from pr in Ravner.Inventory.ProjectRole,
          where:
            pr.project_id == ^invite.target_project_id and pr.person_id == ^person.id and
              pr.role == ^role_str
      )

    if is_nil(existing_role) do
      Ravner.Inventory.create_project_role(
        %{project_id: invite.target_project_id, person_id: person.id, role: role_str},
        actor: admin_actor
      )
    end
  end

  defp ensure_project_role_from_invite(_invite, _person, _admin_actor), do: :ok
end
