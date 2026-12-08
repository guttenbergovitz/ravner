defmodule Ravner.Governance.AshDomain do
  @moduledoc """
  Ash governance domain for compliance workflows such as time-bounded
  `Ravner.Governance.RiskException` approvals and audit trails (ADR 0021).
  """
  use Ash.Domain,
    extensions: [AshPaperTrail.Domain, AshAi]

  paper_trail do
    include_versions?(true)
  end

  authorization do
    authorize(:by_default)
  end

  resources do
    resource(Ravner.Governance.RiskException)
  end

  tools do
    tool(:list_risk_exceptions, Ravner.Governance.RiskException, :read,
      select: [
        :id,
        :target_type,
        :target_id,
        :finding_ref,
        :title,
        :justification,
        :status,
        :expires_at,
        :owner_person_id,
        :approved_by_id
      ],
      description: "List formal time-bounded risk exceptions and waivers"
    )

    tool(:get_risk_exception, Ravner.Governance.RiskException, :read,
      get_by: :id,
      select: [
        :id,
        :target_type,
        :target_id,
        :finding_ref,
        :title,
        :justification,
        :status,
        :expires_at,
        :revoked_at,
        :revocation_reason,
        :owner_person_id,
        :approved_by_id
      ],
      description: "Get risk exception governance details by ID"
    )
  end
end
