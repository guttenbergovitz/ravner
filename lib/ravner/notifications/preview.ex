defmodule Ravner.Notifications.Preview do
  @moduledoc """
  Who an alert about a domain would reach, and which domains would reach nobody or are
  never scanned on their own.
  """

  import Ecto.Query

  alias Ravner.Domains.Domain
  alias Ravner.Notifications.{AudienceResolver, Rules}
  alias Ravner.Repo

  @doc "Scannable domains with whether they are scanned automatically."
  def domains do
    Domain
    |> where([d], d.lifecycle_state in ^Domain.scannable_states())
    |> join(:left, [d], m in assoc(d, :domain_metadata))
    |> order_by([d], asc: d.name)
    |> select([d, m], %{id: d.id, name: d.name, scheduled?: not is_nil(m.scan_interval_days)})
    |> Repo.all()
  end

  @doc "Audience of every connected rule for one domain, as if the rule were on."
  def for_domain(domain_id, rules) do
    for rule <- rules, Rules.connected?(rule.event_type) do
      audience = AudienceResolver.resolve(%{domain_id: domain_id}, %{rule | enabled: true})

      %{
        rule: rule,
        emails: audience.email_recipients,
        channels: audience.chatops_channels
      }
    end
  end

  @doc "Domains without a project manager or product owner to e-mail, and unscheduled ones."
  def gaps(rules) do
    domains = domains()
    rule = Enum.find(rules, &(&1.event_type == "domain_finding"))

    %{
      domains: domains,
      total: length(domains),
      unscheduled: Enum.reject(domains, & &1.scheduled?),
      without_owner:
        Enum.filter(
          domains,
          &(AudienceResolver.resolve(%{domain_id: &1.id}, rule).functional_emails == [])
        )
    }
  end
end
