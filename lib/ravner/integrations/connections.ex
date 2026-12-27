defmodule Ravner.Integrations.Connections do
  @moduledoc """
  Every outside service an administrator can connect, in one catalogue: what it needs, whether
  it works, a test with values that are not saved yet, and saving.

  Values live where the rest of the application reads them: `Ravner.DeliverySettings`, and
  `Ravner.Integrations.VCS` for repositories. A stored repository token changes only when
  somebody enters a new one.
  """

  import Swoosh.Email, only: [new: 0, to: 2, from: 2, subject: 2, text_body: 2]

  alias Ravner.Crypto.TokenStore
  alias Ravner.{DeliverySettings, Mailer}
  alias Ravner.Integrations.{IssueTracker, VCS}
  alias Ravner.Integrations.Connections.Catalogue
  alias Ravner.Notifications.{TelegramDispatcher, WebhookDispatcher}
  alias Ravner.Uptime.SmsAdapter

  @type service :: Catalogue.service()
  @type state :: :connected | :server | :off
  @type tested :: %{ok?: boolean(), on: String.t()} | nil

  defdelegate groups, to: Catalogue
  defdelegate get(id), to: Catalogue

  @doc "`:server` means that only the server configuration has it."
  @spec state(service()) :: state()
  def state(%{kind: :repositories, id: id}) do
    case VCS.status(id).source do
      :database -> :connected
      :env -> :server
      :none -> :off
    end
  end

  def state(service) do
    cond do
      saved?(service) -> :connected
      on_server?(service) -> :server
      true -> :off
    end
  end

  @doc "The result of the last test, or nil after a change that was not tested."
  @spec tested(service()) :: tested()
  def tested(service) do
    case String.split(DeliverySettings.get(test_key(service)) || "", " ") do
      [result, on] -> %{ok?: result == "ok", on: on}
      _ -> nil
    end
  end

  @doc "Saved values for the form. Secrets are left out."
  @spec values(service()) :: %{String.t() => String.t()}
  def values(%{kind: :repositories, id: id}) do
    case VCS.status(id).active_integration do
      nil ->
        %{}

      saved ->
        %{
          "workspace" => saved.workspace,
          "repo_slug" => saved.repo_slug,
          "base_url" => saved.settings["base_url"]
        }
    end
  end

  def values(service) do
    for f <- service.fields, not f.secret?, v = DeliverySettings.get(f.key), into: %{} do
      {f.name, v}
    end
  end

  @spec secret_saved?(service(), Catalogue.field()) :: boolean()
  def secret_saved?(%{kind: :repositories}, _field), do: false
  def secret_saved?(_service, field), do: DeliverySettings.configured?(field.key)

  @doc "Whether a repository token entered now would be stored encrypted."
  @spec tokens_encrypted?() :: boolean()
  def tokens_encrypted?, do: TokenStore.key_ready?()

  @doc "Messages about missing or malformed values, in the order of the form."
  @spec errors(service(), map()) :: [String.t()]
  def errors(service, input) do
    given = clean(service, input)
    moved? = moved?(service, given)

    Enum.flat_map(service.fields, fn f ->
      case given[f.name] do
        nil -> missing(f, f.secret? and secret_saved?(service, f), moved?)
        value -> malformed(f, value)
      end
    end)
  end

  defp missing(field, true = _saved?, true = _moved?),
    do: ["#{field.label}: enter it again, because the address changed."]

  defp missing(%{required?: true} = field, false, _moved?), do: ["#{field.label} is missing."]
  defp missing(_field, _saved?, _moved?), do: []

  defp malformed(%{type: "url"} = field, value) do
    if https?(value), do: [], else: ["#{field.label} must start with https://."]
  end

  defp malformed(%{type: "number"} = field, value) do
    if value =~ ~r/^[1-9]\d{0,4}$/, do: [], else: ["#{field.label} must be a number."]
  end

  defp malformed(_field, _value), do: []

  @doc "Tries the connection with the given values. An empty secret means the saved one."
  @spec test(service(), map(), String.t() | nil) :: {:ok, String.t()} | {:error, String.t()}
  def test(service, input, recipient \\ nil) do
    values = with_saved_secrets(service, clean(service, input))

    result =
      try do
        run(service, values, recipient)
      rescue
        e -> {:error, Exception.message(e)}
      end

    case result do
      {:ok, message} -> {:ok, message}
      {:error, reason} -> {:error, reason |> explain() |> hide_secrets(service, values)}
    end
  end

  @doc "Tests a saved repository connection and remembers the result."
  @spec test_saved(service()) :: {:ok, String.t()} | {:error, String.t()}
  def test_saved(%{kind: :repositories, id: id} = service) do
    result =
      case VCS.resolve_credentials(id) do
        nil -> {:error, "The saved token cannot be read."}
        credentials -> vcs_result(VCS.test_connection(id, credentials), credentials.workspace)
      end

    remember(service, result)
    result
  end

  @doc "Saves and switches the connection on. `result` is the last test of these values."
  @spec save(service(), map(), {:ok | :error, String.t()} | nil) :: :ok | {:error, [String.t()]}
  def save(service, input, result \\ nil) do
    with [] <- errors(service, input),
         :ok <- store(service, clean(service, input)) do
      remember(service, result)
      :ok
    else
      {:error, message} -> {:error, [message]}
      errors -> {:error, errors}
    end
  end

  @doc "Removes the saved values. The server configuration, if any, applies again."
  @spec disconnect(service()) :: :ok
  def disconnect(%{kind: kind} = service) when kind != :repositories do
    for f <- service.fields, not f.shared?, do: DeliverySettings.delete(f.key)
    DeliverySettings.delete(elem(service.switch, 0))
    DeliverySettings.delete(test_key(service))
    :ok
  end

  # --- State ---

  defp saved?(%{switch: {key, value}} = service) do
    DeliverySettings.get(key) == value and
      Enum.all?(service.fields, fn f ->
        not f.required? or f.shared? or DeliverySettings.configured?(f.key)
      end)
  end

  defp on_server?(%{id: "smtp"}) do
    DeliverySettings.current_email_provider() == "smtp" and
      System.get_env("SMTP_HOST") not in [nil, ""]
  end

  defp on_server?(%{kind: :sms, id: id}) do
    SmsAdapter.adapter() == SmsAdapter.adapter_for(id)
  end

  defp on_server?(_service), do: false

  defp test_key(service), do: "connection_test_#{service.id}"

  defp remember(service, nil), do: DeliverySettings.delete(test_key(service))

  defp remember(service, {result, _message}) do
    word = if result == :ok, do: "ok", else: "failed"
    DeliverySettings.set(test_key(service), "#{word} #{Date.utc_today()}")
  end

  # --- Values ---

  defp clean(service, input) do
    for f <- service.fields, v = trim(f, input[f.name]), into: %{}, do: {f.name, v}
  end

  defp trim(field, value) when is_binary(value) do
    value = String.trim(value)
    value = if field.type == "url", do: String.trim_trailing(value, "/"), else: value
    if value != "", do: value
  end

  defp trim(_field, _value), do: nil

  # A saved secret must not travel to an address it was not entered for.
  defp moved?(service, given) do
    saved = values(service)
    Enum.any?(service.fields, &(&1.address? and given[&1.name] != saved[&1.name]))
  end

  defp https?(value) do
    case URI.new(value) do
      {:ok, %{scheme: "https", host: host}} when host not in [nil, ""] -> true
      _ -> false
    end
  end

  defp with_saved_secrets(%{kind: :repositories}, values), do: values

  defp with_saved_secrets(service, values) do
    for f <- service.fields, f.secret?, values[f.name] == nil, reduce: values do
      acc -> Map.put(acc, f.name, DeliverySettings.get(f.key))
    end
  end

  defp store(%{kind: :repositories, id: id} = service, values) do
    attrs = %{
      name: "#{service.label} (#{values["workspace"]})",
      provider: id,
      workspace: values["workspace"],
      token: values["token"],
      token_type: if(values["repo_slug"], do: "repository", else: "workspace"),
      repo_slug: values["repo_slug"],
      active: true,
      settings: Map.take(values, ["base_url"])
    }

    saved =
      case VCS.status(id).active_integration_id do
        nil -> VCS.create_integration(attrs)
        saved_id -> saved_id |> VCS.get_integration!() |> VCS.update_integration(attrs)
      end

    case saved do
      {:ok, _} -> :ok
      {:error, %{errors: [{_, {message, _}} | _]}} -> {:error, "Not saved: #{message}."}
    end
  end

  defp store(%{switch: {key, value}} = service, values) do
    for f <- service.fields do
      case values[f.name] do
        nil -> unless f.secret?, do: DeliverySettings.delete(f.key)
        given -> DeliverySettings.set(f.key, given, secret: f.secret?)
      end
    end

    DeliverySettings.set(key, value)
    :ok
  end

  # --- Tests ---

  defp run(%{kind: :email, id: id}, values, recipient) do
    config = Mailer.adapter_config(id, fn "email_" <> name -> values[name] end)

    email =
      new()
      |> to(recipient)
      |> from({values["from_name"] || "Ravner", values["from_address"]})
      |> subject("[Ravner] Test message")
      |> text_body("This is a test from Ravner. If you can read it, e-mail works.")

    with {:ok, _} <- Mailer.deliver(email, config),
         do: {:ok, "The message to #{recipient} was accepted. Check that it arrived."}
  end

  defp run(%{kind: :sms, id: id}, values, recipient) do
    with {:ok, _} <- SmsAdapter.send_with(id, values, recipient, "Ravner test message."),
         do: {:ok, "The message to #{recipient} was accepted. Check that it arrived."}
  end

  defp run(%{kind: :chat, id: "telegram"}, values, _recipient) do
    with {:ok, _} <-
           TelegramDispatcher.dispatch(values["secret"], values["chat_id"], "test", chat_test()),
         do: {:ok, "The message was accepted. Check the chat."}
  end

  defp run(%{kind: :chat, id: id}, values, _recipient) do
    with {:ok, _} <- WebhookDispatcher.dispatch(values["secret"], id, "test", chat_test()),
         do: {:ok, "The message was accepted. Check the channel."}
  end

  defp run(%{kind: :tickets, id: id}, values, _recipient) do
    IssueTracker.test_connection(id, values)
  end

  defp run(%{kind: :repositories, id: id}, values, _recipient) do
    credentials = %{
      workspace: values["workspace"],
      token: values["token"],
      app_password: values["token"],
      token_type: if(values["repo_slug"], do: "repository", else: "workspace"),
      repo_slug: values["repo_slug"],
      settings: Map.take(values, ["base_url"])
    }

    vcs_result(VCS.test_connection(id, credentials), values["workspace"])
  end

  defp vcs_result(:ok, workspace), do: {:ok, "The token can read #{workspace}."}
  defp vcs_result({:error, reason}, _workspace), do: {:error, reason}

  defp chat_test do
    %{
      event: "test",
      message: "Test message from Ravner.",
      sent_at: DateTime.utc_now(),
      ravner_url: Ravner.endpoint_url()
    }
  end

  defp explain({:status, status, _body}), do: explain({:http_error, status})

  defp explain({:http_error, status}) when status in [401, 403],
    do: "The service refused the credentials or their permissions (HTTP #{status})."

  defp explain({:http_error, 404}),
    do: "The service does not know this address or name (HTTP 404)."

  defp explain({:http_error, status}), do: "The service answered with an error (HTTP #{status})."

  defp explain(%{reason: reason}) when is_atom(reason),
    do: "The service could not be reached (#{reason}). Check the address and the network."

  defp explain(reason) when is_binary(reason), do: reason
  defp explain(reason), do: "The service answered: #{String.slice(inspect(reason), 0, 200)}"

  # Error texts of libraries sometimes repeat the address or the key.
  defp hide_secrets(message, service, values) do
    for f <- service.fields, f.secret?, secret = values[f.name], reduce: message do
      acc -> String.replace(acc, secret, "•••")
    end
  end
end
