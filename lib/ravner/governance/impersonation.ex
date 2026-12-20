defmodule Ravner.Governance.Impersonation do
  @moduledoc """
  Request-scoped record of the administrator who is masquerading as the acting user.

  While an admin masquerades, the Ash actor is the target user, so the audit trail would
  name the target as the author of changes the admin made. The web layer sets the admin id
  here for the current request or LiveView process; `Ravner.Governance.VersionActor` copies
  it into `impersonated_by_id` of every version written in that process.

  Only web entry points set it, and they reset it on every request or mount, so a
  process never carries another session's administrator.
  """

  @key :ravner_impersonated_by_id

  @doc "Sets the masquerading administrator id, or clears it with `nil`."
  @spec put(integer() | nil) :: :ok
  def put(nil) do
    Process.delete(@key)
    :ok
  end

  def put(admin_id) when is_integer(admin_id) do
    Process.put(@key, admin_id)
    :ok
  end

  @doc "Returns the masquerading administrator id for this process, or `nil`."
  @spec current() :: integer() | nil
  def current, do: Process.get(@key)
end
