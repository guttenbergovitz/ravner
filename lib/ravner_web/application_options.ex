defmodule RavnerWeb.ApplicationOptions do
  @moduledoc """
  Choices for application fields, shared by every form that edits them.

  A form that lacks a stored value makes the browser pick another one and saves it, so all
  forms use these lists.
  """

  def app_types do
    [
      {"Not known yet", "unknown"},
      {"Storefront / E-Commerce", "storefront"},
      {"Website / Marketing", "website"},
      {"API / Backend Service", "api"},
      {"CMS / Content Platform", "cms"},
      {"CRM", "crm"},
      {"PIM / Product Catalog", "pim"},
      {"ERP", "erp"},
      {"Customer / Partner Portal", "portal"},
      {"Integration Hub / Middleware", "integration_hub"}
    ]
  end

  def criticalities do
    [
      {"Not known yet", "unknown"},
      {"Mission Critical", "mission_critical"},
      {"Tier 1", "tier_1"},
      {"Tier 2", "tier_2"},
      {"Operational", "operational"},
      {"Internal", "internal"},
      {"Low", "low"}
    ]
  end

  def code_custodies do
    [
      {"Not known yet", "unknown"},
      {"Internal Team", "internal"},
      {"External Agency", "agency"},
      {"Hybrid (Internal + Agency)", "hybrid"},
      {"Third-Party Vendor / SaaS", "vendor"}
    ]
  end

  def documentation_statuses do
    [
      {"Documented", "documented"},
      {"Partial", "partial"},
      {"Outdated", "outdated"},
      {"Undocumented", "undocumented"}
    ]
  end

  def lifecycle_states do
    [
      {"Active", "active"},
      {"Priority", "priority"},
      {"Under Review", "under_review"},
      {"Planned", "planned"},
      {"Under Migration", "under_migration"},
      {"Deprecated", "deprecated"},
      {"Decommissioned", "decommissioned"}
    ]
  end
end
