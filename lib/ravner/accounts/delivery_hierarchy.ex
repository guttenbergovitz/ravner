defmodule Ravner.Accounts.DeliveryHierarchy do
  @moduledoc """
  Queries for the Delivery & PM Hierarchy view (Delivery Heads, PM Supervisors,
  Project Managers, and their assigned projects).
  """

  import Ecto.Query

  alias Ravner.Accounts.User
  alias Ravner.Inventory.{Project, ProjectRole}
  alias Ravner.Repo

  @spec load(map() | nil) :: %{
          delivery_heads: [User.t()],
          supervisors: [User.t()],
          pms: [map()]
        }
  def load(scope) do
    delivery_heads =
      Repo.all(
        from u in User,
          where: u.role == :delivery_head and u.active == true,
          preload: [:person],
          order_by: [asc: u.name, asc: u.email]
      )

    supervisors_query =
      from u in User,
        where: u.role == :pm_supervisor and u.active == true,
        preload: [:person, subordinates: [:person]],
        order_by: [asc: u.name, asc: u.email]

    supervisors =
      if scope && scope.role == :pm_supervisor do
        Repo.all(from q in supervisors_query, where: q.id == ^scope.user.id)
      else
        Repo.all(supervisors_query)
      end

    pm_query =
      from u in User,
        where: u.role == :project_manager and u.active == true,
        preload: [:person, :supervisor],
        order_by: [asc: u.name, asc: u.email]

    raw_pms =
      cond do
        scope && scope.role == :pm_supervisor ->
          Repo.all(from q in pm_query, where: q.supervisor_id == ^scope.user.id)

        scope && scope.role == :project_manager ->
          Repo.all(from q in pm_query, where: q.id == ^scope.user.id)

        true ->
          Repo.all(pm_query)
      end

    person_ids =
      raw_pms
      |> Enum.map(&(&1.person && &1.person.id))
      |> Enum.reject(&is_nil/1)

    leadership_projects =
      if person_ids != [] do
        from(p in Project,
          where: p.project_manager_id in ^person_ids,
          preload: [:organization]
        )
        |> Repo.all()
        |> Enum.group_by(& &1.project_manager_id)
      else
        %{}
      end

    role_projects =
      if person_ids != [] do
        from(pr in ProjectRole,
          where: pr.person_id in ^person_ids,
          join: p in assoc(pr, :project),
          preload: [project: :organization]
        )
        |> Repo.all()
        |> Enum.group_by(& &1.person_id, & &1.project)
      else
        %{}
      end

    pms =
      Enum.map(raw_pms, fn pm ->
        pid = pm.person && pm.person.id
        direct = Map.get(leadership_projects, pid, [])
        from_roles = Map.get(role_projects, pid, [])
        all_proj = Enum.uniq_by(direct ++ from_roles, & &1.id)
        Map.put(pm, :assigned_projects, all_proj)
      end)

    %{
      delivery_heads: delivery_heads,
      supervisors: supervisors,
      pms: pms
    }
  end
end
