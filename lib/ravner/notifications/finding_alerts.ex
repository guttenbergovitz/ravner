defmodule Ravner.Notifications.FindingAlerts do
  @moduledoc """
  Turns scan results into events for the configurable notification rules. One message per
  scan and event, listing only problems that are new or came back.
  """

  require Logger

  alias Ravner.Domains.Domain
  alias Ravner.Notifications.Router
  alias Ravner.Repo

  @doc "New or returned problems of a domain."
  def domain(domain_id, problems) do
    case {serious(problems, ~w(critical high)), Repo.get(Domain, domain_id)} do
      {[], _} ->
        :ok

      {_, nil} ->
        :ok

      {found, domain} ->
        route("domain_finding", %{domain_id: domain.id}, found, %{
          domain_id: domain.id,
          domain_name: domain.name,
          ravner_url: url("/domains/#{domain.id}/security")
        })
    end
  end

  @doc "New or returned problems of a repository."
  def repository(repository, problems) do
    {secrets, vulnerabilities} =
      Enum.split_with(problems, &(&1.detail["source"] == "repo_secrets"))

    context = %{
      project_repository_id: repository.id,
      project_id: repository.project_id,
      domain_id: repository.domain_id
    }

    payload = %{
      repository_id: repository.id,
      repository_name: repository.external_id || repository.url,
      repository_url: repository.url,
      project_id: repository.project_id,
      domain_id: repository.domain_id,
      ravner_url:
        url(
          if repository.project_id,
            do: "/admin/projects/#{repository.project_id}",
            else: "/admin/repositories"
        )
    }

    for {event, found} <- [
          {"secret_leak", secrets},
          {"critical_cve", serious(vulnerabilities, ["critical"])},
          {"high_cve", serious(vulnerabilities, ["high"])}
        ],
        found != [] do
      first = hd(found).detail

      details =
        Map.take(first, ~w(rule_name file_path line_number masked_value))
        |> Map.put("cve_id", first["cve"] || first["osv_id"])

      route(event, context, found, Map.merge(payload, details))
    end

    :ok
  end

  @doc "Leaked credentials that a breach lookup found for the first time."
  def breach(_domain_id, _domain_name, []), do: :ok

  def breach(domain_id, domain_name, findings) do
    found = Enum.map(findings, &%{key: "#{domain_id}:#{&1.title}", title: String.trim(&1.title)})

    route("breach_finding", %{domain_id: domain_id}, found, %{
      domain_id: domain_id,
      domain_name: domain_name,
      ravner_url: url("/domains/#{domain_id}/security")
    })
  end

  @doc "A certificate with 14 days or less left. The rule's cooldown limits repeats."
  def certificate(domain_id, domain_name, days) when is_integer(days) and days <= 14 do
    event = if days < 7, do: "ssl_expiry_urgent", else: "ssl_expiry_warning"

    deliver(event, %{domain_id: domain_id}, %{
      domain_id: domain_id,
      domain_name: domain_name,
      days_remaining: days,
      title: "Certificate expires in #{days} day(s)",
      dedup_key: "ssl:#{domain_id}",
      ravner_url: url("/domains/#{domain_id}")
    })
  end

  def certificate(_domain_id, _domain_name, _days), do: :ok

  defp serious(problems, severities), do: Enum.filter(problems, &(&1.severity in severities))

  defp route(event, context, found, payload) do
    titles = found |> Enum.take(3) |> Enum.map_join("; ", & &1.title)
    more = if length(found) > 3, do: " (and #{length(found) - 3} more)", else: ""

    keys =
      found
      |> Enum.map(& &1.key)
      |> Enum.sort()
      |> Enum.join()
      |> then(&Base.encode16(:crypto.hash(:sha256, &1), case: :lower))

    deliver(
      event,
      context,
      Map.merge(payload, %{
        count: length(found),
        title: "#{length(found)} new or returned: #{titles}#{more}",
        dedup_key: "history:#{event}:#{keys}"
      })
    )
  end

  # Alerting is a side effect of a scan whose results are already saved: log, never raise.
  defp deliver(event, context, payload) do
    {:ok, _} = Router.route_event(event, context, payload)
    :ok
  rescue
    error ->
      Logger.error("Notification #{event} not sent: #{Exception.message(error)}")
  end

  defp url(path), do: Ravner.endpoint_url() <> path
end
