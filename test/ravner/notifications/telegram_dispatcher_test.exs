defmodule Ravner.Notifications.TelegramDispatcherTest do
  use Ravner.DataCase, async: true

  alias Ravner.DeliverySettings
  alias Ravner.Notifications
  alias Ravner.Notifications.TelegramDispatcher

  describe "format_message/2" do
    test "escapes HTML special characters and includes Ravner link" do
      msg =
        TelegramDispatcher.format_message(:domain_down, %{
          domain_name: "shop.<script>alert(1)</script>.com",
          message: "502 & timeout > 5s",
          ravner_url: "https://ravner.example.com/domains/42"
        })

      assert msg =~ "<b>Domain Down: shop.&lt;script&gt;alert(1)&lt;/script&gt;.com</b>"
      assert msg =~ "502 &amp; timeout &gt; 5s"
      assert msg =~ ~s(<a href="https://ravner.example.com/domains/42">View in Ravner</a>)
    end
  end

  describe "dispatch/5" do
    test "rejects missing or blank credentials" do
      assert {:error, :missing_credentials} =
               TelegramDispatcher.dispatch(nil, "-1001", :test, %{})

      assert {:error, :missing_credentials} =
               TelegramDispatcher.dispatch("token", "   ", :test, %{})
    end

    test "posts HTML message to Telegram Bot API via Req" do
      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:telegram_request, conn.request_path, Jason.decode!(body)})

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          200,
          Jason.encode!(%{"ok" => true, "result" => %{"message_id" => 7}})
        )
      end

      assert {:ok, %Req.Response{status: 200}} =
               TelegramDispatcher.dispatch(
                 "123456:TESTTOKEN",
                 "-1001234567890",
                 :test,
                 %{message: "Hello from test"},
                 req_options: [plug: plug, retry: false]
               )

      assert_receive {:telegram_request, "/bot123456:TESTTOKEN/sendMessage", payload}
      assert payload["chat_id"] == "-1001234567890"
      assert payload["parse_mode"] == "HTML"
      assert payload["text"] =~ "Ravner Test Notification"
      assert payload["text"] =~ "Hello from test"
    end

    test "returns status error tuple on non-2xx Telegram response" do
      plug = fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(
          401,
          Jason.encode!(%{"ok" => false, "description" => "Unauthorized"})
        )
      end

      assert {:error, {:status, 401, %{"ok" => false}}} =
               TelegramDispatcher.dispatch(
                 "bad-token",
                 "-1001234567890",
                 :test,
                 %{},
                 req_options: [plug: plug, retry: false]
               )
    end
  end

  describe "Notifications.send_test_channel/2" do
    test "returns error when channel is not configured or unknown" do
      assert {:error, :not_configured} = Notifications.send_test_channel(:slack)
      assert {:error, :not_configured} = Notifications.send_test_channel(:telegram)
      assert {:error, :unknown_channel} = Notifications.send_test_channel(:carrier_pigeon)
    end

    test "dispatches Slack test notification using encrypted webhook URL" do
      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("slack", %{
                 "enabled" => "true",
                 "secret" => "https://hooks.slack.com/services/T1/B2/SECRET"
               })

      test_pid = self()

      plug = fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:slack_payload, Jason.decode!(body)})
        Plug.Conn.send_resp(conn, 200, "ok")
      end

      assert {:ok, %Req.Response{status: 200}} =
               Notifications.send_test_channel(:slack, req_options: [plug: plug, retry: false])

      assert_receive {:slack_payload, %{"blocks" => _blocks}}
    end

    test "dispatches Telegram test notification using encrypted token and chat_id" do
      assert {:ok, :saved} =
               DeliverySettings.save_chatops_channel("telegram", %{
                 "enabled" => "true",
                 "secret" => "99999:SECRET",
                 "chat_id" => "-100777"
               })

      plug = fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, Jason.encode!(%{"ok" => true}))
      end

      assert {:ok, %Req.Response{status: 200}} =
               Notifications.send_test_channel(:telegram, req_options: [plug: plug, retry: false])
    end
  end
end
