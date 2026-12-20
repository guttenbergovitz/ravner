defmodule Ravner.Integrations.VCS.FetchFileAbsenceTest do
  @moduledoc """
  A 404 on a file is only "file absent" when the repository itself is reachable.
  Otherwise GitHub, GitLab and Bitbucket answer 404 for private repos without
  access, and that must not let the scanner treat the file as confirmed absent.
  """
  use ExUnit.Case, async: false

  alias Ravner.Integrations.VCS
  alias Ravner.Integrations.VCS.{Bitbucket, GitHub, GitLab}

  @creds %{token: "t", workspace: "acme"}

  setup do
    on_exit(fn ->
      Application.delete_env(:ravner, :vcs_req_options)
      Application.delete_env(:ravner, :bitbucket_req_opts)
    end)

    :ok
  end

  defp stub(repo_status, file_path_marker, repo_path?) do
    plug = fn conn ->
      path = conn.request_path

      cond do
        String.contains?(path, file_path_marker) ->
          Plug.Conn.send_resp(conn, 404, "{}")

        repo_path?.(path) ->
          Plug.Conn.send_resp(conn, repo_status, "{}")

        true ->
          Plug.Conn.send_resp(conn, 500, "{}")
      end
    end

    Application.put_env(:ravner, :vcs_req_options, plug: plug)
    Application.put_env(:ravner, :bitbucket_req_opts, plug: plug)
  end

  defp assert_absent(result) do
    assert {:error, msg} = result
    assert VCS.file_absent_error?(msg)
    assert String.starts_with?(msg, "File '.env'")
  end

  defp assert_not_absent(result) do
    assert {:error, msg} = result
    refute VCS.file_absent_error?(msg)
  end

  describe "GitHub" do
    test "404 with reachable repo means the file is absent" do
      stub(200, "/contents/", &String.ends_with?(&1, "/repos/acme/app"))
      assert_absent(GitHub.fetch_file(@creds, "acme/app", ".env", "main"))
    end

    test "404 with unreachable repo is not reported as absent" do
      stub(404, "/contents/", &String.ends_with?(&1, "/repos/acme/app"))
      assert_not_absent(GitHub.fetch_file(@creds, "acme/app", ".env", "main"))
    end
  end

  describe "GitLab" do
    test "404 with reachable repo means the file is absent" do
      stub(200, "/repository/files/", &String.ends_with?(&1, "/projects/acme%2Fapp"))
      assert_absent(GitLab.fetch_file(@creds, "acme/app", ".env", "main"))
    end

    test "404 with unreachable repo is not reported as absent" do
      stub(404, "/repository/files/", &String.ends_with?(&1, "/projects/acme%2Fapp"))
      assert_not_absent(GitLab.fetch_file(@creds, "acme/app", ".env", "main"))
    end
  end

  describe "Bitbucket" do
    test "404 with reachable repo means the file is absent" do
      stub(200, "/src/", &String.ends_with?(&1, "/repositories/acme/app"))
      assert_absent(Bitbucket.fetch_file(@creds, "app", ".env", "main"))
    end

    test "404 with unreachable repo is not reported as absent" do
      stub(404, "/src/", &String.ends_with?(&1, "/repositories/acme/app"))
      assert_not_absent(Bitbucket.fetch_file(@creds, "app", ".env", "main"))
    end
  end
end
