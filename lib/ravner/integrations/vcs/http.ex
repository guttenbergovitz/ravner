defmodule Ravner.Integrations.VCS.Http do
  @moduledoc """
  Shared HTTP, credential, timestamp, and error-parsing helpers for VCS adapters
  (`Bitbucket`, `GitHub`, `GitLab`).
  """

  @doc """
  Normalizes a string parameter by trimming whitespace and turning empty strings into `nil`.
  """
  @spec normalize_param(term()) :: term()
  def normalize_param(nil), do: nil

  def normalize_param(val) when is_binary(val) do
    case String.trim(val) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  def normalize_param(val), do: val

  @doc """
  Fetches a credential field from a map supporting both atom and string keys,
  normalizing blank strings to `nil`.
  """
  @spec fetch_cred(map(), atom()) :: term()
  def fetch_cred(credentials, key) when is_map(credentials) and is_atom(key) do
    normalize_param(Map.get(credentials, key) || Map.get(credentials, Atom.to_string(key)))
  end

  @doc """
  Resolves a repository path by prefixing `workspace` when `repo_slug` is unqualified.
  """
  @spec resolve_repo_path(String.t() | nil, String.t()) :: String.t()
  def resolve_repo_path(workspace, repo_slug) when is_binary(repo_slug) do
    if String.contains?(repo_slug, "/") do
      repo_slug
    else
      "#{workspace}/#{repo_slug}"
    end
  end

  @doc """
  Parses an ISO-8601 timestamp string into a `DateTime`, returning `nil` on invalid input.
  """
  @spec parse_datetime(String.t() | nil) :: DateTime.t() | nil
  def parse_datetime(nil), do: nil

  def parse_datetime(str) when is_binary(str) do
    case DateTime.from_iso8601(str) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  @doc """
  Extracts a human-readable error message from a decoded VCS JSON error body.
  """
  @spec extract_error_message(term()) :: String.t() | nil
  def extract_error_message(%{"error" => %{"message" => msg}}) when is_binary(msg), do: msg
  def extract_error_message(%{"message" => msg}) when is_binary(msg), do: msg
  def extract_error_message(%{"error" => msg}) when is_binary(msg), do: msg
  def extract_error_message(_), do: nil
end
