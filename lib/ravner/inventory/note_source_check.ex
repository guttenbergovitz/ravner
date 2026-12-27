defmodule Ravner.Inventory.NoteSourceCheck do
  @moduledoc "Policy check: the actor is the person a discovery note comes from."
  use Ash.Policy.SimpleCheck

  import Ecto.Query, only: [from: 2]

  @impl true
  def describe(_opts), do: "actor is the source of the note"

  # No structs here: the note's module needs this one to compile.
  @impl true
  def match?(%{id: user_id}, %{subject: %{data: %{source_person_id: id}}}, _opts)
      when is_integer(id) and is_integer(user_id) do
    Ravner.Repo.exists?(from(p in "people", where: p.id == ^id and p.user_id == ^user_id))
  end

  def match?(_actor, _context, _opts), do: false
end
