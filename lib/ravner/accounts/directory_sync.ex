defmodule Ravner.Accounts.DirectorySync do
  @moduledoc """
  Keeps authentication accounts (`Ravner.Accounts.User`) synchronized with
  governance ownership profiles (`Ravner.Inventory.Person`) and provides
  live RBAC scope previews for admin directory views.
  """

  import Ecto.Query

  alias Ravner.Accounts.{ScopeResolver, User}
  alias Ravner.Inventory
  alias Ravner.Inventory.Person
  alias Ravner.Repo

  @type scope_preview :: %{
          global?: boolean(),
          role: User.role(),
          linked_person: Person.t() | nil,
          projects_count: non_neg_integer(),
          domains_count: non_neg_integer()
        }

  @doc """
  Ensures the given `User` has a linked `Ravner.Inventory.Person` profile.

  Resolution order:
  1. Returns the already-linked `Person` (`person.user_id == user.id`).
  2. Links an existing unlinked `Person` whose email matches `user.email` (case-insensitive).
  3. Creates a new `Person` from `user.name` and `user.email`, linked to `user.id`.
  """
  @spec ensure_person_for_user(User.t(), keyword()) ::
          {:ok, Person.t()} | {:error, term()}
  def ensure_person_for_user(%User{} = user, opts \\ []) do
    case find_linked_person(user.id) do
      %Person{} = linked ->
        {:ok, linked}

      nil ->
        link_by_email_or_create(user, opts)
    end
  end

  @doc """
  Idempotently links all unlinked `Person` records whose email matches an existing
  `User` without a linked `Person`. Returns `{:ok, linked_count}`.
  """
  @spec auto_link_matching_people(keyword()) :: {:ok, non_neg_integer()} | {:error, term()}
  def auto_link_matching_people(opts \\ []) do
    linked_user_ids =
      Person
      |> where([p], not is_nil(p.user_id))
      |> select([p], p.user_id)
      |> Repo.all()
      |> Map.new(&{&1, true})

    users_by_email =
      User
      |> where([u], not is_nil(u.email))
      |> Repo.all()
      |> Enum.reject(&Map.has_key?(linked_user_ids, &1.id))
      |> Map.new(fn u -> {String.downcase(String.trim(u.email)), u} end)

    unlinked_people =
      Person
      |> where([p], is_nil(p.user_id) and not is_nil(p.email))
      |> Repo.all()

    Enum.reduce_while(unlinked_people, {:ok, 0}, fn person, {:ok, count} ->
      email_key = String.downcase(String.trim(person.email))

      case Map.get(users_by_email, email_key) do
        nil ->
          {:cont, {:ok, count}}

        %User{id: user_id} ->
          case Inventory.update_person(person, %{user_id: user_id}, opts) do
            {:ok, _} -> {:cont, {:ok, count + 1}}
            {:error, :forbidden} -> {:halt, {:error, :forbidden}}
            {:error, _} -> {:cont, {:ok, count}}
          end
      end
    end)
  end

  @doc """
  Returns a concise RBAC scope preview for a user so admins can immediately verify
  whether a scoped user sees their assigned projects and domains.
  """
  @spec user_scope_preview(User.t()) :: scope_preview()
  def user_scope_preview(%User{} = user) do
    scope = ScopeResolver.resolve(user)

    %{
      global?: scope.global?,
      role: scope.role,
      linked_person: scope.person,
      projects_count: length(scope.project_ids),
      domains_count: length(scope.domain_ids)
    }
  end

  defp find_linked_person(user_id) do
    Repo.one(from p in Person, where: p.user_id == ^user_id, limit: 1)
  end

  defp link_by_email_or_create(%User{} = user, opts) do
    email = String.trim(user.email || "")

    existing =
      if email != "" do
        Repo.one(
          from p in Person,
            where: is_nil(p.user_id) and fragment("lower(?)", p.email) == ^String.downcase(email),
            limit: 1
        )
      end

    case existing do
      %Person{} = person ->
        Inventory.update_person(person, %{user_id: user.id}, opts)

      nil ->
        {first_name, last_name} = split_name(user.name, email)

        Inventory.create_person(
          %{
            first_name: first_name,
            last_name: last_name,
            email: email,
            user_id: user.id
          },
          opts
        )
    end
  end

  defp split_name(name, email) do
    trimmed = String.trim(name || "")

    case String.split(trimmed, ~r/\s+/, parts: 2, trim: true) do
      [first, last] ->
        {first, last}

      [single] ->
        {single, "User"}

      [] ->
        local = email |> String.split("@") |> List.first() || "Ravner"
        {String.capitalize(local), "User"}
    end
  end
end
