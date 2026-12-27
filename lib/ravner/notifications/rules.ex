defmodule Ravner.Notifications.Rules do
  @moduledoc """
  Governance facade for `Ravner.Notifications.Rule` with recommended healthy defaults,
  actor-attributed updates via `AshPaperTrail` + `VersionActor`, and full reset support.
  """

  require Ash.Query

  alias Ravner.Governance.AshRunner
  alias Ravner.Notifications.Rule

  @all_chatops_and_email ["email", "slack", "teams", "discord", "telegram"]

  @default_rule_specs [
    %{
      event_type: "uptime_down",
      label: "Domain Down (Uptime Outage)",
      description:
        "Notify functional owners and ChatOps immediately; escalate to business owners after 30 minutes if unacknowledged.",
      enabled: true,
      notify_functional_owners: true,
      notify_business_owners: true,
      notify_security_admins: false,
      channels: @all_chatops_and_email,
      cooldown_minutes: 15,
      business_escalation_minutes: 30
    },
    %{
      event_type: "uptime_recovered",
      label: "Domain Recovered",
      description:
        "Notify functional owners and ChatOps when an outage clears; notify business owners when previously escalated.",
      enabled: true,
      notify_functional_owners: true,
      notify_business_owners: false,
      notify_security_admins: false,
      channels: @all_chatops_and_email,
      cooldown_minutes: 0,
      business_escalation_minutes: 0
    },
    %{
      event_type: "secret_leak",
      label: "Active Secret Leak",
      description:
        "Immediate high-priority alert to functional owners, business owners, security admins, and ChatOps.",
      enabled: false,
      notify_functional_owners: true,
      notify_business_owners: true,
      notify_security_admins: true,
      channels: @all_chatops_and_email,
      cooldown_minutes: 60,
      business_escalation_minutes: 0
    },
    %{
      event_type: "critical_cve",
      label: "Critical Vulnerability (CVE)",
      description:
        "Notify functional owners, business owners, security admins, and ChatOps on critical dependency vulnerabilities.",
      enabled: false,
      notify_functional_owners: true,
      notify_business_owners: true,
      notify_security_admins: true,
      channels: @all_chatops_and_email,
      cooldown_minutes: 1_440,
      business_escalation_minutes: 0
    },
    %{
      event_type: "high_cve",
      label: "High Vulnerability (CVE)",
      description:
        "Notify functional owners and ChatOps on high-severity vulnerabilities without paging business owners by default.",
      enabled: false,
      notify_functional_owners: true,
      notify_business_owners: false,
      notify_security_admins: false,
      channels: @all_chatops_and_email,
      cooldown_minutes: 1_440,
      business_escalation_minutes: 0
    },
    %{
      event_type: "ssl_expiry_urgent",
      label: "SSL Certificate Expiring (< 7 days / Expired)",
      description:
        "Urgent certificate expiry alert for functional owners, business owners, and ChatOps.",
      enabled: false,
      notify_functional_owners: true,
      notify_business_owners: true,
      notify_security_admins: false,
      channels: @all_chatops_and_email,
      cooldown_minutes: 1_440,
      business_escalation_minutes: 0
    },
    %{
      event_type: "ssl_expiry_warning",
      label: "SSL Certificate Warning (< 14 days)",
      description: "Early renewal reminder for functional owners and ChatOps every 72 hours.",
      enabled: false,
      notify_functional_owners: true,
      notify_business_owners: false,
      notify_security_admins: false,
      channels: @all_chatops_and_email,
      cooldown_minutes: 4_320,
      business_escalation_minutes: 0
    },
    %{
      event_type: "breach_finding",
      label: "Data Breach Exposure Finding",
      description:
        "Alert functional owners, business owners, security admins, and ChatOps when breach exposures are detected.",
      enabled: true,
      notify_functional_owners: true,
      notify_business_owners: true,
      notify_security_admins: true,
      channels: @all_chatops_and_email,
      cooldown_minutes: 1_440,
      business_escalation_minutes: 0
    },
    %{
      event_type: "domain_finding",
      label: "Domain Finding (Critical / High)",
      description:
        "Notify functional owners, security admins and ChatOps when a scan finds a new or returned critical or high problem on a domain.",
      enabled: false,
      notify_functional_owners: true,
      notify_business_owners: false,
      notify_security_admins: true,
      channels: @all_chatops_and_email,
      cooldown_minutes: 1_440,
      business_escalation_minutes: 0
    }
  ]

  @connected ~w(secret_leak critical_cve high_cve ssl_expiry_urgent ssl_expiry_warning domain_finding)

  @doc "True when events actually reach the rule. The others can be edited but send nothing."
  @spec connected?(String.t()) :: boolean()
  def connected?(event_type), do: event_type in @connected

  @order_index @default_rule_specs
               |> Enum.with_index()
               |> Map.new(fn {spec, idx} -> {spec.event_type, idx} end)

  @doc """
  Returns the recommended default specifications for all supported notification events.
  """
  @spec default_rule_specs() :: [map()]
  def default_rule_specs, do: @default_rule_specs

  @doc """
  Idempotently creates any missing default notification rules in the database.
  """
  @spec ensure_default_rules!(keyword()) :: :ok
  def ensure_default_rules!(opts \\ []) do
    auth = AshRunner.auth_opts(opts)

    existing_types =
      Rule
      |> Ash.read!(auth)
      |> MapSet.new(& &1.event_type)

    Enum.each(@default_rule_specs, fn spec ->
      unless MapSet.member?(existing_types, spec.event_type) do
        Rule
        |> Ash.Changeset.for_create(:create, spec, auth)
        |> Ash.create()
      end
    end)

    :ok
  end

  @doc """
  Lists all notification rules in canonical display order, seeding missing defaults first.
  """
  @spec list_rules(keyword()) :: [Rule.t()]
  def list_rules(opts \\ []) do
    ensure_default_rules!(opts)

    Rule
    |> Ash.read!(AshRunner.auth_opts(opts))
    |> Enum.sort_by(&Map.get(@order_index, &1.event_type, 999))
  end

  @doc """
  Fetches a single notification rule by `event_type`, seeding missing defaults if needed.
  """
  @spec get_rule_by_event_type(String.t() | atom(), keyword()) :: Rule.t() | nil
  def get_rule_by_event_type(event_type, opts \\ []) do
    type_str = to_string(event_type)
    ensure_default_rules!(opts)

    Rule
    |> Ash.Query.filter(event_type == ^type_str)
    |> Ash.read_one!(AshRunner.auth_opts(opts))
  end

  @doc """
  Updates a notification rule using the `:update` Ash action with actor attribution.
  """
  @spec update_rule(Rule.t(), map(), keyword()) :: {:ok, Rule.t()} | {:error, term()}
  def update_rule(%Rule{} = rule, attrs, opts \\ []) do
    rule
    |> Ash.Changeset.for_update(:update, attrs, AshRunner.auth_opts(opts))
    |> Ash.update()
  end

  @doc """
  Toggles a notification rule's `enabled` flag via the explicit `:toggle_enabled` action.
  """
  @spec toggle_rule(Rule.t(), boolean(), keyword()) :: {:ok, Rule.t()} | {:error, term()}
  def toggle_rule(%Rule{} = rule, enabled, opts \\ []) when is_boolean(enabled) do
    rule
    |> Ash.Changeset.for_update(:toggle_enabled, %{enabled: enabled}, AshRunner.auth_opts(opts))
    |> Ash.update()
  end

  @doc """
  Resets all notification rules to their recommended healthy defaults via `:reset_rule`
  so every change is captured in the `AshPaperTrail` audit log with the acting admin.
  """
  @spec reset_to_defaults(keyword()) :: {:ok, [Rule.t()]} | {:error, term()}
  def reset_to_defaults(opts \\ []) do
    ensure_default_rules!(opts)
    auth = AshRunner.auth_opts(opts)

    existing_by_type =
      Rule
      |> Ash.read!(auth)
      |> Map.new(&{&1.event_type, &1})

    results =
      Enum.reduce_while(@default_rule_specs, {:ok, []}, fn spec, {:ok, acc} ->
        rule = Map.fetch!(existing_by_type, spec.event_type)
        # Resetting settings must not silently switch alerting on or off.
        dropped = if connected?(spec.event_type), do: [:event_type, :enabled], else: [:event_type]
        reset_attrs = Map.drop(spec, dropped)

        case rule
             |> Ash.Changeset.for_update(:reset_rule, reset_attrs, auth)
             |> Ash.update() do
          {:ok, updated} -> {:cont, {:ok, [updated | acc]}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)

    case results do
      {:ok, rules} -> {:ok, Enum.reverse(rules)}
      error -> error
    end
  end

  @doc """
  Returns `AshPaperTrail` audit versions for the given rule ID, newest first, with `:actor` loaded.
  """
  @spec list_rule_versions(integer(), keyword()) :: [map()]
  def list_rule_versions(rule_id, opts \\ []) when is_integer(rule_id) do
    AshRunner.list_versions(Rule.Version, rule_id, Keyword.put_new(opts, :load, [:actor]))
  end
end
