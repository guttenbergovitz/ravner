defmodule Ravner.Domains.Renewals do
  @moduledoc """
  Unified chronological renewal feed aggregating Primary operational SSL/TLS
  certificates (`Apex`, `www.*`, `:priority`) and operational WHOIS/RDAP
  domain registrations (ADR 0020).
  """

  alias Ravner.Domains.{Domain, Query}

  @type renewal_item :: %{
          id: String.t(),
          kind: :ssl | :whois,
          domain_id: integer(),
          title: String.t(),
          subtitle: String.t() | nil,
          expires_at: DateTime.t(),
          days_remaining: integer(),
          lifecycle_state: atom(),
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

    (ssl_items ++ whois_items)
    |> Enum.sort_by(&DateTime.to_unix(&1.expires_at))
  end

  defp primary_domain?(cert) do
    is_nil(cert.parent_domain_id) or
      String.starts_with?(String.downcase(cert.name || ""), "www.") or
      cert.lifecycle_state == :priority
  end
end
