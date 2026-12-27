defmodule Ravner.Notifications.TelegramDispatcher do
  @moduledoc """
  Telegram Bot API notification dispatcher using `:req`.

  Formats Ravner security, uptime, and governance alerts as HTML messages
  and posts them to `https://api.telegram.org/bot<token>/sendMessage`.
  Bot tokens are never logged.
  """

  require Logger

  @type event_type :: String.t() | atom()

  @timeout_ms 5_000
  @max_retries 2
  @api_base "https://api.telegram.org"

  @doc """
  Dispatches a formatted HTML message to a Telegram chat via the Bot API.
  """
  @spec dispatch(String.t() | nil, String.t() | nil, event_type(), map(), keyword()) ::
          {:ok, Req.Response.t()} | {:error, term()}
  def dispatch(bot_token, chat_id, event_type, data, opts \\ [])

  def dispatch(bot_token, chat_id, event_type, data, opts)
      when is_binary(bot_token) and is_binary(chat_id) do
    token = String.trim(bot_token)
    target_chat = String.trim(chat_id)

    if token == "" or target_chat == "" do
      {:error, :missing_credentials}
    else
      send_message(token, target_chat, event_type, data, opts)
    end
  end

  def dispatch(_bot_token, _chat_id, _event_type, _data, _opts) do
    {:error, :missing_credentials}
  end

  @doc """
  Formats an alert payload into a Telegram-safe HTML message.
  """
  @spec format_message(event_type(), map()) :: String.t()
  def format_message(event_type, data) when is_map(data) do
    event_str = to_string(event_type)
    title = event_title(event_str, data)
    lines = event_lines(event_str, data)
    ravner_url = fetch_field(data, :ravner_url)

    body =
      [
        "<b>#{escape_html(title)}</b>"
        | Enum.map(lines, fn {label, val} ->
            "<b>#{escape_html(label)}:</b> #{escape_html(to_string(val))}"
          end)
      ]
      |> maybe_append_mentions(data)
      |> maybe_append_link(ravner_url)
      |> Enum.join("\n")

    body
  end

  defp send_message(token, chat_id, event_type, data, opts) do
    base_url = Keyword.get(opts, :api_base, @api_base)
    url = "#{base_url}/bot#{token}/sendMessage"

    payload = %{
      "chat_id" => chat_id,
      "text" => format_message(event_type, data),
      "parse_mode" => "HTML",
      "disable_web_page_preview" => true
    }

    req_opts =
      Keyword.get(
        opts,
        :req_options,
        Application.get_env(:ravner, :telegram_req_options, [])
      )

    req =
      Req.new(
        url: url,
        json: payload,
        receive_timeout: @timeout_ms,
        connect_options: [timeout: @timeout_ms],
        retry: :transient,
        max_retries: @max_retries
      )
      |> Req.merge(req_opts)

    case Req.post(req) do
      {:ok, %Req.Response{status: status, body: %{"ok" => true}} = resp}
      when status in 200..299 ->
        {:ok, resp}

      {:ok, %Req.Response{status: status} = resp} when status in 200..299 ->
        {:ok, resp}

      {:ok, %Req.Response{status: status, body: resp_body}} ->
        Logger.warning(
          "Telegram delivery to chat #{chat_id} returned status #{status}: #{inspect(resp_body)}"
        )

        {:error, {:status, status, resp_body}}

      {:error, reason} = err ->
        Logger.warning("Telegram delivery to chat #{chat_id} failed: #{inspect(reason)}")
        err
    end
  end

  defp event_title("test", _data), do: "Ravner Test Notification"

  defp event_title("vulnerability_known_exploited", data),
    do: "Known exploited vulnerability: #{fetch_field(data, :cve_id) || "unknown"}"

  defp event_title("vulnerability_blocked", data),
    do: "Policy BLOCK: #{fetch_field(data, :cve_id) || "unknown"}"

  defp event_title("domain_down", data),
    do: "Domain Down: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title("domain_up", data),
    do: "Domain Recovered: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title("domain_degraded", data),
    do: "Domain Degraded: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title("ssl_expiry", data),
    do: "SSL Expiring Soon: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title("vulnerability_critical", data),
    do: "Critical CVE: #{fetch_field(data, :repository_name) || "Repository"}"

  defp event_title("secret_leak", data),
    do: "Secret Leak Detected: #{fetch_field(data, :repository_name) || "Repository"}"

  defp event_title("domain_expiry", data),
    do: "Domain Expiry Warning: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title("domain_finding", data),
    do: "New problem on domain: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title("uptime_down", data),
    do: "Site down: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title("uptime_recovered", data),
    do: "Site back up: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title("breach_finding", data),
    do: "Leaked credentials: #{fetch_field(data, :domain_name) || "Unknown"}"

  defp event_title(other, _data), do: "Ravner Alert (#{other})"

  defp event_lines("test", data) do
    [
      {"Message", fetch_field(data, :message) || "Test notification from Ravner."},
      {"Channel", "Telegram Bot API"}
    ]
  end

  defp event_lines(_event_type, data) do
    [
      {"Domain", fetch_field(data, :domain_name)},
      {"Repository", fetch_field(data, :repository_name)},
      {"CVE", fetch_field(data, :cve_id)},
      {"Rule", fetch_field(data, :rule_name)},
      {"Days Remaining", fetch_field(data, :days_remaining)},
      {"Details", fetch_field(data, :message) || fetch_field(data, :title)}
    ]
    |> Enum.reject(fn {_label, val} -> is_nil(val) or val == "" end)
  end

  defp maybe_append_mentions(lines, data) do
    handles =
      (fetch_field(data, :telegram_handles) || [])
      |> List.wrap()
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    labels =
      (fetch_field(data, :owner_labels) || [])
      |> List.wrap()
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()

    cond do
      handles != [] ->
        formatted =
          Enum.map_join(handles, " ", fn h ->
            if String.starts_with?(h, "@"), do: h, else: "@#{h}"
          end)

        lines ++ ["<b>Assigned:</b> #{escape_html(formatted)}"]

      labels != [] ->
        lines ++ ["<b>Assigned:</b> #{escape_html(Enum.join(labels, ", "))}"]

      true ->
        lines
    end
  end

  defp maybe_append_link(lines, url) when is_binary(url) and url != "" do
    lines ++ ["", ~s(<a href="#{escape_html(url)}">View in Ravner</a>)]
  end

  defp maybe_append_link(lines, _), do: lines

  defp fetch_field(data, key) do
    Map.get(data, key) || Map.get(data, Atom.to_string(key))
  end

  defp escape_html(text) when is_binary(text) do
    text
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end
end
