defmodule Ravner.Integrations.VCS.GitLab do
  @moduledoc """
  GitLab REST API v4 adapter.
  Implements `Ravner.Integrations.VCS.Adapter` using `:req`.
  Supports GitLab.com and self-hosted GitLab instances via Project/Group/Personal Access Tokens.
  """

  @behaviour Ravner.Integrations.VCS.Adapter

  alias Ravner.Integrations.VCS.Commit
  alias Ravner.Integrations.VCS.Http
  alias Ravner.Integrations.VCS.Repository
  alias Ravner.Integrations.VCS.TechDetector

  @default_base_url "https://gitlab.com/api/v4"

  @impl true
  def test_connection(credentials) do
    workspace = get_workspace(credentials)
    client = build_client(credentials)

    if is_binary(workspace) and workspace != "" do
      test_gitlab_workspace(client, workspace)
    else
      test_gitlab_user(client)
    end
  end

  defp test_gitlab_workspace(client, workspace) do
    encoded_group = URI.encode_www_form(workspace)

    case Req.get(client, url: "/groups/#{encoded_group}") do
      {:ok, %Req.Response{status: 200}} -> :ok
      {:ok, %Req.Response{status: 404}} -> test_gitlab_fallback_user(client, workspace)
      other -> handle_gitlab_error(other)
    end
  end

  defp test_gitlab_fallback_user(client, workspace) do
    case Req.get(client, url: "/users", params: [username: workspace]) do
      {:ok, %Req.Response{status: 200, body: [_ | _]}} ->
        :ok

      {:ok, %Req.Response{status: 200, body: []}} ->
        {:error, "GitLab group or user '#{workspace}' not found"}

      other ->
        handle_gitlab_error(other)
    end
  end

  defp test_gitlab_user(client) do
    case Req.get(client, url: "/user") do
      {:ok, %Req.Response{status: 200}} -> :ok
      other -> handle_gitlab_error(other)
    end
  end

  defp handle_gitlab_error({:ok, %Req.Response{status: 401}}),
    do: {:error, "Authentication failed: invalid GitLab Access Token"}

  defp handle_gitlab_error({:ok, %Req.Response{status: 403}}),
    do: {:error, "Access denied: check token permissions (read_api, read_repository)"}

  defp handle_gitlab_error({:ok, %Req.Response{status: status, body: body}}),
    do: {:error, Http.extract_error_message(body) || "GitLab API error (HTTP #{status})"}

  defp handle_gitlab_error({:error, reason}),
    do: {:error, "Failed to connect to GitLab: #{inspect(reason)}"}

  @impl true
  def list_repositories(credentials, opts \\ []) do
    workspace = get_workspace(credentials)
    client = build_client(credentials)
    limit = Keyword.get(opts, :limit, 50)
    search = Keyword.get(opts, :search)

    {url, base_params} =
      if is_binary(workspace) and workspace != "" do
        encoded = URI.encode_www_form(workspace)
        {"/groups/#{encoded}/projects", [include_subgroups: true]}
      else
        {"/projects", [membership: true]}
      end

    params =
      base_params ++
        [
          per_page: min(limit, 100),
          order_by: "updated_at",
          sort: "desc"
        ]

    params =
      if search && search != "" do
        Keyword.put(params, :search, search)
      else
        params
      end

    case Req.get(client, url: url, params: params) do
      {:ok, %Req.Response{status: 200, body: items}} when is_list(items) ->
        {:ok, Enum.map(items, &map_repository/1)}

      {:ok, %Req.Response{status: status, body: body}} ->
        msg = Http.extract_error_message(body) || "Failed to list repositories (HTTP #{status})"
        {:error, msg}

      {:error, reason} ->
        {:error, "GitLab connection error: #{inspect(reason)}"}
    end
  end

  @impl true
  def get_repository(credentials, repo_slug) do
    workspace = get_workspace(credentials)
    client = build_client(credentials)
    project_path = resolve_project_path(workspace, repo_slug)
    encoded = URI.encode_www_form(project_path)

    case Req.get(client, url: "/projects/#{encoded}") do
      {:ok, %Req.Response{status: 200, body: item}} ->
        {:ok, map_repository(item)}

      {:ok, %Req.Response{status: 404}} ->
        {:error, "Repository '#{project_path}' not found on GitLab"}

      {:ok, %Req.Response{status: status, body: body}} ->
        msg = Http.extract_error_message(body) || "Failed to fetch repository (HTTP #{status})"
        {:error, msg}

      {:error, reason} ->
        {:error, "GitLab connection error: #{inspect(reason)}"}
    end
  end

  @impl true
  def list_commits(credentials, repo_slug, opts \\ []) do
    workspace = get_workspace(credentials)
    client = build_client(credentials)
    project_path = resolve_project_path(workspace, repo_slug)
    encoded = URI.encode_www_form(project_path)
    limit = Keyword.get(opts, :limit, 10)

    params = [per_page: min(limit, 100)]

    case Req.get(client, url: "/projects/#{encoded}/repository/commits", params: params) do
      {:ok, %Req.Response{status: 200, body: items}} when is_list(items) ->
        {:ok, Enum.map(items, &map_commit/1)}

      {:ok, %Req.Response{status: 404}} ->
        {:error, "Repository '#{project_path}' not found on GitLab"}

      {:ok, %Req.Response{status: status, body: body}} ->
        msg = Http.extract_error_message(body) || "Failed to fetch commits (HTTP #{status})"
        {:error, msg}

      {:error, reason} ->
        {:error, "GitLab connection error: #{inspect(reason)}"}
    end
  end

  @impl true
  def detect_tech_stack(credentials, repo_slug, default_branch \\ "main") do
    workspace = get_workspace(credentials)
    client = build_client(credentials)
    project_path = resolve_project_path(workspace, repo_slug)
    encoded = URI.encode_www_form(project_path)

    # 1. Fetch language statistics from GitLab API
    detected_from_api =
      case Req.get(client, url: "/projects/#{encoded}/languages") do
        {:ok, %Req.Response{status: 200, body: %{} = langs}} ->
          Map.keys(langs)

        _ ->
          []
      end

    # 2. Inspect root repository tree for manifest files
    manifest_files = [
      "mix.exs",
      "package.json",
      "tsconfig.json",
      "pom.xml",
      "build.gradle",
      "requirements.txt",
      "pyproject.toml",
      "Pipfile",
      "composer.json",
      "Cargo.toml",
      "go.mod",
      "Dockerfile",
      "docker-compose.yml",
      ".gitlab-ci.yml"
    ]

    discovered_files =
      case Req.get(client,
             url: "/projects/#{encoded}/repository/tree",
             params: [ref: default_branch, per_page: 100]
           ) do
        {:ok, %Req.Response{status: 200, body: tree}} when is_list(tree) ->
          tree
          |> Enum.map(& &1["name"])
          |> Enum.filter(&(&1 in manifest_files))
          |> MapSet.new()

        _ ->
          MapSet.new()
      end

    # 3. If package.json is present, parse dependencies
    package_json =
      if "package.json" in discovered_files do
        case fetch_file(credentials, repo_slug, "package.json", default_branch) do
          {:ok, content} -> content
          _ -> nil
        end
      else
        nil
      end

    file_techs = TechDetector.detect_technologies(discovered_files, package_json)
    all_techs = Enum.uniq(detected_from_api ++ file_techs)

    {:ok, all_techs}
  end

  @impl true
  def list_directory(credentials, repo_slug, dir, branch) do
    workspace = get_workspace(credentials)
    client = build_client(credentials)
    encoded_project = URI.encode_www_form(resolve_project_path(workspace, repo_slug))

    case Req.get(client,
           url: "/projects/#{encoded_project}/repository/tree",
           params: [path: dir, ref: branch, per_page: 100]
         ) do
      {:ok, %Req.Response{status: 200, body: items}} when is_list(items) ->
        if length(items) == 100 do
          {:error, "listing of '#{dir}' is truncated: more than 100 entries"}
        else
          {:ok, for(%{"type" => "blob", "path" => path} <- items, do: path)}
        end

      {:ok, %Req.Response{status: 404}} ->
        {:ok, []}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, Http.extract_error_message(body) || "Failed to list '#{dir}' (HTTP #{status})"}

      {:error, reason} ->
        {:error, "GitLab connection error: #{inspect(reason)}"}
    end
  end

  @impl true
  def fetch_file(credentials, repo_slug, path, branch \\ "main") do
    workspace = get_workspace(credentials)
    client = build_client(credentials)
    project_path = resolve_project_path(workspace, repo_slug)
    encoded_project = URI.encode_www_form(project_path)
    encoded_file = URI.encode_www_form(path)

    case Req.get(client,
           url: "/projects/#{encoded_project}/repository/files/#{encoded_file}/raw",
           params: [ref: branch]
         ) do
      {:ok, %Req.Response{status: 200, body: body}} when is_binary(body) ->
        {:ok, body}

      {:ok, %Req.Response{status: 200, body: body}} when is_map(body) or is_list(body) ->
        {:ok, Jason.encode!(body)}

      {:ok, %Req.Response{status: 404}} ->
        file_404(client, "/projects/#{encoded_project}", path, branch)

      {:ok, %Req.Response{status: status, body: body}} ->
        msg = Http.extract_error_message(body) || "Failed to fetch file (HTTP #{status})"
        {:error, msg}

      {:error, reason} ->
        {:error, "GitLab connection error: #{inspect(reason)}"}
    end
  end

  # ── Internal Helpers ─────────────────────────────────────────────────────────

  @doc """
  Builds an authenticated Req client for GitLab API.
  Uses PRIVATE-TOKEN header or Bearer authorization header.
  """
  @spec build_client(map() | keyword()) :: Req.Request.t()
  def build_client(credentials) when is_list(credentials), do: build_client(Map.new(credentials))

  def build_client(credentials) when is_map(credentials) do
    token = Http.fetch_cred(credentials, :token)
    settings = Map.get(credentials, :settings) || Map.get(credentials, "settings") || %{}

    raw_base_url =
      Http.normalize_param(settings[:base_url] || settings["base_url"])

    base_url = safe_base_url(raw_base_url)

    headers = [
      {"accept", "application/json"},
      {"user-agent", "Ravner-Security-Scanner/1.0"}
    ]

    headers =
      if token && token != "" do
        [{"private-token", token} | headers]
      else
        headers
      end

    # Redirects are not followed: a redirect could send the private token to another host.
    Req.new(base_url: base_url, headers: headers, redirect: false)
    |> Req.merge(Application.get_env(:ravner, :vcs_req_options, []))
  end

  # The token goes to this URL, so only an https URL without credentials or a query is
  # accepted. Anything else falls back to the default instead of receiving the token.
  @doc false
  def safe_base_url(nil), do: @default_base_url

  def safe_base_url(raw) when is_binary(raw) do
    case URI.parse(String.trim(raw)) do
      %URI{scheme: "https", host: host, userinfo: nil, query: nil, fragment: nil}
      when is_binary(host) and host != "" ->
        String.trim_trailing(raw, "/") |> String.trim()

      _ ->
        @default_base_url
    end
  end

  def safe_base_url(_), do: @default_base_url

  # A 404 on a file means "absent" only when the repository itself is reachable.
  # Private repos without access also answer 404, which must not look like a missing file.
  defp file_404(client, repo_url, path, branch) do
    case Req.get(client, url: repo_url) do
      {:ok, %Req.Response{status: 200}} ->
        {:error, "File '#{path}' not found on branch '#{branch}'"}

      {:ok, %Req.Response{status: 404}} ->
        {:error, "Repository not found or token lacks access (file '#{path}' not checked)"}

      {:ok, %Req.Response{status: status}} ->
        {:error, "Failed to verify repository access (HTTP #{status}) for file '#{path}'"}

      {:error, reason} ->
        {:error, "connection error while verifying repository: #{inspect(reason)}"}
    end
  end

  defp get_workspace(credentials), do: Http.fetch_cred(credentials, :workspace)

  defp resolve_project_path(workspace, repo_slug),
    do: Http.resolve_repo_path(workspace, repo_slug)

  defp map_repository(item) do
    %Repository{
      name: item["name"] || item["path"],
      full_name: item["path_with_namespace"] || item["name"],
      url: item["web_url"] || "",
      clone_url: item["http_url_to_repo"],
      provider: :gitlab,
      description: item["description"],
      main_language: nil,
      default_branch: item["default_branch"] || "main",
      is_private: item["visibility"] == "private",
      updated_at: Http.parse_datetime(item["last_activity_at"])
    }
  end

  defp map_commit(item) do
    hash = item["id"] || ""

    %Commit{
      hash: hash,
      short_hash: String.slice(hash, 0, 8),
      message: String.trim(item["message"] || item["title"] || ""),
      author_name: item["author_name"],
      author_email: item["author_email"],
      committed_at: Http.parse_datetime(item["committed_date"]),
      url: item["web_url"]
    }
  end
end
