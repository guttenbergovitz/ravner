defmodule Ravner.Integrations.IssueTracker do
  @moduledoc """
  Unified Jira REST API v3 and GitHub Issues integration built on `:req` (ADR 0022).
  Creates remediation tickets from findings or readiness gaps and persists links
  in `external_tickets` to prevent duplicates.
  """

  import Ecto.Query
  require Logger

  alias Ravner.{DeliverySettings, Repo}
  alias Ravner.Integrations.ExternalTicket

  @timeout_ms 8_000

  @spec list_tickets_for_target(String.t(), integer()) :: [ExternalTicket.t()]
  def list_tickets_for_target(target_type, target_id) do
    from(t in ExternalTicket,
      where: t.target_type == ^target_type and t.target_id == ^target_id,
      order_by: [desc: t.inserted_at]
    )
    |> Repo.all()
  end

  @spec find_ticket(String.t(), integer(), String.t()) :: ExternalTicket.t() | nil
  def find_ticket(target_type, target_id, finding_ref) do
    from(t in ExternalTicket,
      where:
        t.target_type == ^target_type and t.target_id == ^target_id and
          t.finding_ref == ^finding_ref,
      limit: 1
    )
    |> Repo.one()
  end

  @doc """
  Creates a ticket in the configured provider (`"jira"` or `"github"`) and records it in `external_tickets`.
  Returns the existing ticket if one already exists for the same `{target_type, target_id, finding_ref, provider}`.
  """
  @spec create_ticket(String.t(), map(), keyword()) ::
          {:ok, ExternalTicket.t()} | {:error, term()}
  def create_ticket(provider, attrs, opts \\ []) when provider in ["jira", "github"] do
    case Repo.get_by(ExternalTicket,
           target_type: attrs.target_type,
           target_id: attrs.target_id,
           finding_ref: attrs.finding_ref,
           provider: provider
         ) do
      %ExternalTicket{} = existing ->
        {:ok, existing}

      nil ->
        with {:ok, %{key: key, url: url}} <- dispatch_create(provider, attrs, opts) do
          %ExternalTicket{}
          |> ExternalTicket.changeset(%{
            target_type: attrs.target_type,
            target_id: attrs.target_id,
            finding_ref: attrs.finding_ref,
            provider: provider,
            external_key: key,
            external_url: url,
            title: attrs.title,
            created_by_id: Keyword.get(opts, :created_by_id)
          })
          |> Repo.insert()
        end
    end
  end

  @doc "Checks the account and that it sees the project or repository. Creates nothing."
  @spec test_connection(String.t(), map()) :: {:ok, String.t()} | {:error, term()}
  def test_connection("jira", values) do
    auth = {:basic, "#{values["email"]}:#{values["api_token"]}"}
    project = values["project_key"]
    get = &test_get("#{values["base_url"]}/rest/api/3/#{&1}", auth)

    # Jira shows some projects to anybody, so the project alone does not prove the token.
    with {:ok, _} <- get.("myself"),
         {:ok, body} <- get.("project/#{URI.encode(project, &URI.char_unreserved?/1)}") do
      {:ok, "The account can see the project #{body["name"] || project}."}
    end
  end

  def test_connection("github_issues", values) do
    repo = values["default_repo"]
    auth = {:bearer, values["token"]}

    with {:ok, _} <- test_get("https://api.github.com/user", auth),
         {:ok, body} <- test_get("https://api.github.com/repos/#{repo}", auth) do
      if body["has_issues"] == false,
        do: {:error, "Issues are switched off in #{repo}."},
        else: {:ok, "The token can see #{repo}."}
    end
  end

  defp test_get(url, auth) do
    # No redirects: the credentials are for this address only.
    Req.new(url: url, auth: auth, receive_timeout: @timeout_ms, retry: false, redirect: false)
    |> Req.merge(Application.get_env(:ravner, :issue_tracker_req_options, []))
    |> Req.get()
    |> case do
      {:ok, %{status: 200, body: body}} when is_map(body) -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:http_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp dispatch_create("jira", attrs, opts) do
    status = DeliverySettings.issue_tracker_status().jira
    token = DeliverySettings.get("jira_api_token")

    if not status.ready? or not is_binary(token) do
      {:error, :jira_not_configured}
    else
      url = "#{status.base_url}/rest/api/3/issue"
      auth = Base.encode64("#{status.email}:#{token}")

      body = %{
        "fields" => %{
          "project" => %{"key" => status.project_key},
          "summary" => attrs.title,
          "issuetype" => %{"name" => status.issue_type},
          "description" => %{
            "type" => "doc",
            "version" => 1,
            "content" => [
              %{
                "type" => "paragraph",
                "content" => [
                  %{"type" => "text", "text" => attrs[:description] || attrs.title}
                ]
              }
            ]
          }
        }
      }

      req =
        Req.new(
          url: url,
          json: body,
          headers: [{"authorization", "Basic #{auth}"}],
          receive_timeout: @timeout_ms,
          retry: false
        )
        |> Req.merge(Keyword.get(opts, :req_options, []))

      case Req.post(req) do
        {:ok, %Req.Response{status: s, body: %{"key" => key}}} when s in 200..299 ->
          {:ok, %{key: key, url: "#{status.base_url}/browse/#{key}"}}

        {:ok, %Req.Response{status: s, body: resp}} ->
          Logger.warning("Jira ticket creation failed (#{s}): #{inspect(resp)}")
          {:error, {:jira_http_error, s}}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end

  defp dispatch_create("github", attrs, opts) do
    status = DeliverySettings.issue_tracker_status().github
    token = DeliverySettings.get("github_issues_token")
    repo = Map.get(attrs, :repo) || status.default_repo

    if not status.ready? or not is_binary(token) or repo == "" do
      {:error, :github_not_configured}
    else
      url = "https://api.github.com/repos/#{repo}/issues"

      body = %{
        "title" => attrs.title,
        "body" => attrs[:description] || attrs.title,
        "labels" => ["ravner", "governance"]
      }

      req =
        Req.new(
          url: url,
          json: body,
          headers: [
            {"authorization", "Bearer #{token}"},
            {"accept", "application/vnd.github+json"}
          ],
          receive_timeout: @timeout_ms,
          retry: false
        )
        |> Req.merge(Keyword.get(opts, :req_options, []))

      case Req.post(req) do
        {:ok, %Req.Response{status: s, body: %{"number" => num, "html_url" => html_url}}}
        when s in 200..299 ->
          {:ok, %{key: "#{repo}##{num}", url: html_url}}

        {:ok, %Req.Response{status: s, body: resp}} ->
          Logger.warning("GitHub issue creation failed (#{s}): #{inspect(resp)}")
          {:error, {:github_http_error, s}}

        {:error, reason} ->
          {:error, reason}
      end
    end
  end
end
