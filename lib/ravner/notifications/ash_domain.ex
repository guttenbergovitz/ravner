defmodule Ravner.Notifications.AshDomain do
  @moduledoc """
  Ash governance domain for configurable notification routing rules and audit history.
  """
  use Ash.Domain,
    extensions: [AshPaperTrail.Domain]

  paper_trail do
    include_versions?(true)
  end

  authorization do
    authorize(:by_default)
  end

  resources do
    resource(Ravner.Notifications.Rule)
  end
end
