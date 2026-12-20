defmodule Ravner.Scans.SecretsFetchStateTest do
  # Secrets auto-resolve only where the file state is known. A failed fetch says nothing
  # about the file, and a resolved secret that reappears is a regression that must show up.
  use Ravner.DataCase, async: false

  alias Ravner.DomainsFixtures
  alias Ravner.Integrations.VCS
  alias Ravner.Inventory
  alias Ravner.Repo
  alias Ravner.Scans.SecretsScanner

  @aws_key "AKIAIOSFODNN7EXAMPLE"
  @env_with_key "AWS_ACCESS_KEY_ID=#{@aws_key}\n"

  setup do
    original_bb_opts = Application.get_env(:ravner, :bitbucket_req_opts)
    on_exit(fn -> restore_env(:bitbucket_req_opts, original_bb_opts) end)

    admin = Ravner.AccountsFixtures.user_fixture()
    {:ok, admin} = admin |> Ravner.Accounts.User.role_changeset(%{role: :admin}) |> Repo.update()

    {:ok, _} =
      VCS.create_integration(%{
        name: "Test Bitbucket",
        provider: "bitbucket",
        workspace: "testorg",
        token: "secret_token_123",
        active: true
      })

    domain =
      DomainsFixtures.domain_fixture(%{
        name: "secrets-state-#{System.unique_integer([:positive])}.com"
      })

    {:ok, repo} =
      Inventory.create_project_repository(
        %{
          domain_id: domain.id,
          url: "https://bitbucket.org/testorg/secrets-state",
          provider: "bitbucket",
          external_id: "secrets-state",
          kind: "api"
        },
        actor: admin
      )

    {:ok, repo: repo}
  end

  defp restore_env(key, nil), do: Application.delete_env(:ravner, key)
  defp restore_env(key, value), do: Application.put_env(:ravner, key, value)

  # Serves `files` as 200, `failing` path as 500, every other path as 404.
  defp stub_bitbucket(files, failing \\ nil) do
    plug = fn conn ->
      path = conn.request_path

      cond do
        failing && String.ends_with?(path, "/" <> failing) ->
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.send_resp(500, Jason.encode!(%{"error" => %{"message" => "boom"}}))

        match = Enum.find(files, fn {f, _} -> String.ends_with?(path, "/" <> f) end) ->
          {_, content} = match

          conn
          |> Plug.Conn.put_resp_content_type("text/plain")
          |> Plug.Conn.send_resp(200, content)

        # Repository root is reachable; a 404 below it means the file is absent.
        not String.contains?(path, "/src/") ->
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.send_resp(200, Jason.encode!(%{"slug" => "stable-app"}))

        true ->
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.send_resp(404, Jason.encode!(%{"error" => %{"message" => "Not found"}}))
      end
    end

    Application.put_env(:ravner, :bitbucket_req_opts, plug: plug)
  end

  # Reads every status: list_repository_secrets/1 defaults to active only.
  defp secret_statuses(repo) do
    import Ecto.Query

    Ravner.Scans.ProjectRepositorySecret
    |> where([s], s.project_repository_id == ^repo.id)
    |> Repo.all()
    |> Map.new(&{&1.file_path, &1.status})
  end

  test "a failed fetch of a file keeps its previously active secrets", %{repo: repo} do
    stub_bitbucket(%{".env" => @env_with_key})
    assert {:ok, _} = SecretsScanner.scan_repository(repo, [])
    assert secret_statuses(repo) == %{".env" => "active"}

    stub_bitbucket(%{}, ".env")
    assert {:ok, _} = SecretsScanner.scan_repository(repo, [])

    assert secret_statuses(repo) == %{".env" => "active"}
  end

  test "a confirmed-absent file resolves its previously active secrets", %{repo: repo} do
    stub_bitbucket(%{".env" => @env_with_key})
    assert {:ok, _} = SecretsScanner.scan_repository(repo, [])

    stub_bitbucket(%{})
    assert {:ok, _} = SecretsScanner.scan_repository(repo, [])

    assert secret_statuses(repo) == %{".env" => "resolved"}
  end

  test "a resolved secret that reappears is reopened, not left resolved", %{repo: repo} do
    stub_bitbucket(%{".env" => @env_with_key})
    assert {:ok, _} = SecretsScanner.scan_repository(repo, [])

    stub_bitbucket(%{})
    assert {:ok, _} = SecretsScanner.scan_repository(repo, [])
    assert secret_statuses(repo) == %{".env" => "resolved"}

    stub_bitbucket(%{".env" => @env_with_key})
    assert {:ok, _} = SecretsScanner.scan_repository(repo, [])
    assert secret_statuses(repo) == %{".env" => "active"}
  end
end
