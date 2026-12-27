defmodule Ravner.Uptime.SmsAdapterTest do
  use Ravner.DataCase, async: false

  alias Ravner.DeliverySettings
  alias Ravner.Uptime.SmsAdapter
  alias Ravner.Uptime.SmsAdapters.{AwsSns, Log, Twilio}

  setup do
    test = self()

    Application.put_env(:ravner, :sms_req_options,
      plug: fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        auth = Plug.Conn.get_req_header(conn, "authorization")
        send(test, {:sms, conn.host, conn.request_path, URI.decode_query(body), auth})

        if conn.host =~ "amazonaws",
          do: Plug.Conn.send_resp(conn, 200, "<MessageId>m-1</MessageId>"),
          else: conn |> Plug.Conn.put_status(201) |> Req.Test.json(%{"sid" => "SM1"})
      end
    )

    on_exit(fn -> Application.delete_env(:ravner, :sms_req_options) end)
  end

  defp save(provider, values) do
    DeliverySettings.set("sms_provider", provider)

    for {k, v} <- values do
      DeliverySettings.set("sms_#{k}", v, secret: k =~ "token" or k =~ "secret")
    end
  end

  test "saved Twilio credentials are used" do
    save("twilio", %{
      "twilio_account_sid" => "AC1",
      "twilio_auth_token" => "tok",
      "twilio_from_number" => "+48100"
    })

    assert SmsAdapter.adapter() == Twilio
    assert {:ok, "SM1"} = SmsAdapter.send_sms("+48200", "hi")
    assert_received {:sms, "api.twilio.com", "/2010-04-01/Accounts/AC1/Messages.json", form, auth}
    assert %{"From" => "+48100", "To" => "+48200", "Body" => "hi"} = form
    assert auth == ["Basic " <> Base.encode64("AC1:tok")]
  end

  test "saved Amazon SNS credentials are used, the sender name is optional" do
    save("aws_sns", %{
      "sns_region" => "eu-west-1",
      "sns_access_key" => "AK",
      "sns_secret_key" => "s"
    })

    assert SmsAdapter.adapter() == AwsSns
    assert {:ok, "m-1"} = SmsAdapter.send_sms("+48200", "hi")
    assert_received {:sms, "sns.eu-west-1.amazonaws.com", "/", %{"PhoneNumber" => "+48200"}, [a]}
    assert a =~ "Credential=AK/"
  end

  test "without a complete saved set the server configuration applies" do
    assert SmsAdapter.adapter() == Log
    save("twilio", %{"twilio_account_sid" => "AC1"})
    assert SmsAdapter.adapter() == Log
    assert {:ok, "log_" <> _} = SmsAdapter.send_sms("+48200", "hi")
    refute_received {:sms, _, _, _, _}
  end
end
