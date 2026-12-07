defmodule Ravner.Domains.Renewals do
  @moduledoc """
  Unified chronological renewal feed aggregating Primary operational SSL/TLS
  certificates (`Apex`, `www.*`, `:priority`) and operational WHOIS/RDAP
  domain registrations (ADR 0020).
  """

  alias Ravner.Domains.{Domain, Query}
  alias Ravner.Governance.RiskExceptions

  @type renewal_item :: %{
          id: String.t(),
          kind: :ssl | :whois | :risk_exception,
          domain_id: integer() | nil,
          title: String.t(),
          subtitle: String.t() | nil,
          expires_at: DateTime.t(),
          days_remaining: integer(),
          lifecycle_state: atom() | String.t(),
          href: String.t()
        }

  @doc """
  Lists unified upcoming and overdue renewals sorted chronologically (`expires_at ASC`).
  """
  @spec list_renewals(keyword()) :: [renewal_item()]
  def list_renewals(opts \\ []) do
    now = Keyword.get(opts, :now, DateTime.utc_now())
    states = Domain.operational_states()

    ssl_items =
      states
      |> Query.list_ssl_certificates()
      |> Enum.filter(&primary_domain?/1)
      |> Enum.map(fn cert ->
        %{
          id: "ssl:#{cert.id}",
          kind: :ssl,
          domain_id: cert.id,
          title: cert.name,
          subtitle: cert.issuer || "SSL / TLS Certificate",
          expires_at: cert.valid_until,
          days_remaining: DateTime.diff(cert.valid_until, now, :day),
          lifecycle_state: cert.lifecycle_state,
          href: "/domains/#{cert.id}"
        }
      end)

    whois_items =
      states
      |> Query.list_domain_registrations()
      |> Enum.map(fn reg ->
        %{
          id: "whois:#{reg.id}",
          kind: :whois,
          domain_id: reg.id,
          title: reg.name,
          subtitle: reg.registrar || "Domain Registration",
          expires_at: reg.expiration_date,
          days_remaining: DateTime.diff(reg.expiration_date, now, :day),
          lifecycle_state: reg.lifecycle_state,
          href: "/domains/#{reg.id}"
        }
      end)

    risk_items =
      RiskExceptions.list_active_risk_exceptions()
      |> Enum.map(fn ex ->
        %{
          id: "risk:#{ex.id}",
          kind: :risk_exception,
          domain_id: nil,
          title: ex.title,
          subtitle: "Risk Exception (#{ex.finding_ref})",
          expires_at: ex.expires_at,
          days_remaining: DateTime.diff(ex.expires_at, now, :day),
          lifecycle_state: ex.status,
          href: "/admin/risk-exceptions"
        }
      end)

    (ssl_items ++ whois_items ++ risk_items)
    |> Enum.sort_by(&DateTime.to_unix(&1.expires_at))
  end

  defp primary_domain?(cert) do
    is_nil(cert.parent_domain_id) or
      String.starts_with?(String.downcase(cert.name || ""), "www.") or
      cert.lifecycle_state == :priority
  end
end
