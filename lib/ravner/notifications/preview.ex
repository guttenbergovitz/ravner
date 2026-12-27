defmodule Ravner.Notifications.Preview do
  @moduledoc """
  Who an alert about a domain would reach, and which domains would reach nobody or are
  never scanned on their own.
  """

  import Ecto.Query

  alias Ravner.Domains.Domain
  alias Ravner.Notifications.{AudienceResolver, Rules}
  alias Ravner.Repo

  @doc "Scannable domains with whether they are scanned and watched automatically."
  def domains do
    Domain
    |> where([d], d.lifecycle_state in ^Domain.scannable_states())
    |> join(:left, [d], m in assoc(d, :domain_metadata))
    |> order_by([d], asc: d.name)
    |> select([d, m], %{
      id: d.id,
      name: d.name,
      scheduled?: not is_nil(m.scan_interval_days),
      watched?: not is_nil(m.heartbeat_interval_minutes)
    })
    |> Repo.all()
  end

  @doc "Audience of every rule for one domain, as if the rule were on."
  def for_domain(domain_id, rules), do: Enum.map(rules, &for_rule(domain_id, &1))

  @doc "Audience of one rule; `later` are the people reached only by the escalation."
  def for_rule(domain_id, rule) do
    audience = AudienceResolver.resolve(%{domain_id: domain_id}, %{rule | enabled: true})

    %{
      rule: rule,
      emails: audience.email_recipients,
      channels: audience.chatops_channels,
      later:
        if(audience.business_escalation_pending? and "email" in rule.channels,
          do: audience.business_emails -- audience.email_recipients,
          else: []
        )
    }
  end

  @doc "Who learns about an outage of the domain through the rules."
  def outage(domain_id), do: for_rule(domain_id, Rules.get_rule_by_event_type("uptime_down"))

  @doc "Domains without a project manager or product owner to e-mail, without a scan schedule and without an uptime check."
  def gaps(rules) do
    domains = domains()
    rule = Enum.find(rules, &(&1.event_type == "domain_finding"))

    %{
      domains: domains,
      total: length(domains),
      unscheduled: Enum.reject(domains, & &1.scheduled?),
      unwatched: Enum.reject(domains, & &1.watched?),
      without_owner:
        Enum.filter(
          domains,
          &(AudienceResolver.resolve(%{domain_id: &1.id}, rule).functional_emails == [])
        )
    }
  end
end
