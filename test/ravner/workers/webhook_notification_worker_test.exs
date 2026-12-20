defmodule Ravner.Workers.WebhookNotificationWorkerTest do
  use ExUnit.Case, async: false

  alias Ravner.Workers.WebhookNotificationWorker

  @blocked "Private and loopback addresses are not allowed"

  test "webhook job without an explicit allow flag refuses loopback targets" do
    job = %Oban.Job{
      args: %{
        "webhook_url" => "http://127.0.0.1:9/hook",
        "event_type" => "test",
        "payload" => %{}
      }
    }

    assert {:error, @blocked} = WebhookNotificationWorker.perform(job)
  end

  test "webhook job refuses a host that resolves to a private address" do
    Application.put_env(:ravner, :webhook_host_resolver, fn _host -> {:ok, [{10, 0, 0, 5}]} end)
    on_exit(fn -> Application.delete_env(:ravner, :webhook_host_resolver) end)

    job = %Oban.Job{
      args: %{
        "webhook_url" => "https://hooks.example.test/x",
        "event_type" => "test",
        "payload" => %{}
      }
    }

    assert {:error, "Host resolves to a private address"} = WebhookNotificationWorker.perform(job)
  end
end
