defmodule Ravner.Governance.VersionActor do
  @moduledoc """
  `AshPaperTrail` mixin that records who performed a versioned action.

  `ash_paper_trail` only stores actors that are themselves Ash resources
  (`belongs_to_actor/3`). Ravner acts with plain `Ravner.Accounts.User` structs
  (LiveViews) or with virtual service actors (API and MCP plugs), so this mixin
  adds an `actor_id` attribute to the version resource and fills it from the
  actor on the version changeset through a global change.

  The `actor` relationship has no foreign key on purpose: audit history must
  survive user deletion, and `label/1` still renders a stable fallback for
  deleted or virtual actors.

  Add it to the `paper_trail` block of the audited resource:

      paper_trail do
        mixin(Ravner.Governance.VersionActor)
      end

  Every version table using the mixin needs a matching `actor_id` column:

      alter table(:applications_versions) do
        add :actor_id, :bigint
      end

  Load the relationship where the actor is displayed, for example with
  `Ravner.Governance.AshRunner.list_versions/3` and `load: [:actor]`.
  """

  # Virtual service actors (`RavnerWeb.Plugs.RequireApiAuth` and
  # `RavnerWeb.Plugs.RequireMcpAuth`) carry id `0` and have no `users` row.
  @service_actor_id 0

  defmacro __using__(_opts) do
    quote do
      attributes do
        attribute :impersonated_by_id, :integer do
          description(
            "Id of the administrator who masqueraded as the actor when this version was written; nil otherwise."
          )

          allow_nil?(true)
          public?(true)
        end

        attribute :actor_id, :integer do
          description(
            "Id of the user who performed the versioned action; nil for anonymous system writes."
          )

          allow_nil?(true)
          public?(true)
        end
      end

      relationships do
        belongs_to :actor, Ravner.Accounts.UserResource do
          domain(Ravner.Accounts.AshDomain)
          attribute_type(:integer)
          allow_nil?(true)
          define_attribute?(false)
          destination_attribute(:id)
          public?(true)
          source_attribute(:actor_id)
        end
      end

      changes do
        change unquote(__MODULE__)
      end
    end
  end

  use Ash.Resource.Change

  @doc """
  Global change that copies the actor of the version changeset into `actor_id`.

  Accepts user structs and scope-shaped actors; anything else (including the
  anonymous system actor map) records `nil`. Also records the masquerading
  administrator from `Ravner.Governance.Impersonation`, so a change made while an
  admin acts as a user is attributed to both.
  """
  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    # Mirrors how `AshPaperTrail` itself reads the actor off the source changeset.
    actor_id = get_in(changeset.context, [:private, :actor]) |> actor_id()

    changeset
    |> Ash.Changeset.force_change_attribute(:actor_id, actor_id)
    |> Ash.Changeset.force_change_attribute(
      :impersonated_by_id,
      Ravner.Governance.Impersonation.current()
    )
  end

  @doc """
  Returns a human readable label for the actor recorded on `version`.

  Prefers the email of the loaded `actor` relationship, then falls back to the
  recorded `actor_id` so deleted users and service actors stay identifiable.
  """
  @spec label(term()) :: String.t()
  def label(%{actor: %{email: email}}) when is_binary(email), do: email

  def label(%{actor: %{email: %Ash.CiString{string: email}}}) when is_binary(email), do: email

  def label(%{actor_id: @service_actor_id}), do: "API / MCP service"
  def label(%{actor_id: id}) when is_integer(id), do: "User ##{id}"
  def label(_version), do: "System"

  defp actor_id(%{user: %{id: id}}) when is_integer(id), do: id
  defp actor_id(%{id: id}) when is_integer(id), do: id
  defp actor_id(_actor), do: nil
end
