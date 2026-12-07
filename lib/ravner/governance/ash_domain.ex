defmodule Ravner.Governance.AshDomain do
  @moduledoc """
  Ash governance domain for compliance workflows such as time-bounded
  `Ravner.Governance.RiskException` approvals and audit trails (ADR 0021).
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
    resource(Ravner.Governance.RiskException)
  end
end
