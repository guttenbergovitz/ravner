defmodule RavnerWeb.AdminLive.ConnectionWizard do
  @moduledoc """
  Connects one service: details, test, save.

  What the administrator types stays in the browser between the steps. The fields are only
  hidden and come with every submit, so no secret is kept in the state of this page.
  """
  use RavnerWeb, :live_view

  alias Ravner.Integrations.Connections

  @steps [choose: "Choose", details: "Details", test: "Test", save: "Save"]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Connections.get(id) do
      nil ->
        {:ok, push_navigate(socket, to: ~p"/admin/settings/connections")}

      service ->
        {:ok,
         assign(socket,
           page_title: "Connect #{service.label}",
           service: service,
           state: Connections.state(service),
           values: Connections.values(service),
           step: :details,
           errors: [],
           testing?: false,
           result: nil
         )}
    end
  end

  @impl true
  def handle_event("submit", _params, %{assigns: %{testing?: true}} = socket),
    do: {:noreply, socket}

  def handle_event("submit", %{"do" => action} = params, socket) do
    values = if is_map(params["values"]), do: params["values"], else: %{}

    case Connections.errors(socket.assigns.service, values) do
      [] -> {:noreply, act(action, values, params["to"], socket)}
      errors -> {:noreply, assign(socket, step: :details, errors: errors, result: nil)}
    end
  end

  def handle_event("back", _params, socket) do
    {:noreply, assign(socket, step: :details, result: nil)}
  end

  defp act("test", values, to, %{assigns: %{service: service}} = socket) do
    if recipient(service) && String.trim(to || "") == "" do
      assign(socket, result: {:error, "Enter where to send the test message."})
    else
      socket
      |> assign(testing?: true, result: nil)
      |> start_async(:test, fn -> Connections.test(service, values, to && String.trim(to)) end)
    end
  end

  defp act("save", values, _to, %{assigns: %{service: service, result: result}} = socket) do
    case Connections.save(service, values, result) do
      :ok ->
        socket
        |> put_flash(:info, "#{service.label} is connected.")
        |> push_navigate(to: ~p"/admin/settings/connections")

      {:error, errors} ->
        assign(socket, step: :details, errors: errors, result: nil)
    end
  end

  defp act(_next, _values, _to, socket), do: assign(socket, step: :test, errors: [], result: nil)

  @impl true
  def handle_async(:test, {:ok, result}, socket) do
    step = if match?({:ok, _}, result), do: :save, else: :test
    {:noreply, assign(socket, testing?: false, result: result, step: step)}
  end

  def handle_async(:test, {:exit, _reason}, socket) do
    result = {:error, "The test stopped unexpectedly."}
    {:noreply, assign(socket, testing?: false, result: result, step: :test)}
  end

  defp recipient(%{kind: :email}), do: {"email", "Send the test to this address"}
  defp recipient(%{kind: :sms}), do: {"tel", "Send the test to this number"}
  defp recipient(_service), do: nil

  defp test_note(%{kind: kind}) when kind in [:email, :sms],
    do: "Ravner sends one real message with the details you entered."

  defp test_note(%{kind: :chat}), do: "Ravner posts one test message to the chat."
  defp test_note(%{kind: :tickets}), do: "Ravner checks the account and does not create a ticket."

  defp test_note(%{kind: :repositories}),
    do: "Ravner checks that the token can read. It changes nothing."

  defp done?(step, current) do
    order = Keyword.keys(@steps)
    Enum.find_index(order, &(&1 == step)) < Enum.find_index(order, &(&1 == current))
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, steps: @steps, recipient: recipient(assigns.service))

    ~H"""
    <Layouts.admin_shell
      flash={@flash}
      current_scope={@current_scope}
      current_path={assigns[:current_path]}
    >
      <div class="page-container max-w-3xl py-10">
        <RavnerWeb.DS.page_header eyebrow="Connections" title={"Connect #{@service.label}"} />

        <ol id="wizard-steps" class="mt-6 flex flex-wrap gap-x-6 gap-y-2 text-sm">
          <li
            :for={{{step, label}, number} <- Enum.with_index(@steps, 1)}
            aria-current={@step == step && "step"}
            class={[
              "flex items-center gap-2",
              @step == step && "font-semibold text-(--text-strong)",
              @step != step && "text-(--muted)"
            ]}
          >
            <span class={[
              "flex size-6 items-center justify-center rounded-full border text-xs",
              @step == step && "border-(--accent) bg-(--accent-soft)",
              @step != step && "border-(--border)"
            ]}>
              <.icon :if={done?(step, @step)} name="hero-check" class="size-3.5" />
              <span :if={not done?(step, @step)}>{number}</span>
            </span>
            <%= if step == :choose do %>
              <.link navigate={~p"/admin/settings/connections"} class="underline">{label}</.link>
            <% else %>
              {label}
            <% end %>
          </li>
        </ol>

        <RavnerWeb.DS.card class="mt-6">
          <form id="connection-form" phx-submit="submit" autocomplete="off">
            <div class={@step != :details && "hidden"}>
              <h2 class="font-display text-xl text-(--text-strong)">Where to find the details</h2>
              <ol class="mt-3 list-decimal space-y-1 pl-5 text-sm text-(--text)">
                <li :for={line <- @service.guide}>{line}</li>
              </ol>
              <p :if={@service.url} class="mt-2 text-sm">
                <a
                  href={@service.url}
                  target="_blank"
                  rel="noopener noreferrer"
                  class="text-(--accent) underline"
                >
                  Open {@service.label}
                </a>
              </p>
              <p
                :if={@service.kind == :repositories and not Connections.tokens_encrypted?()}
                id="wizard-plain-token"
                class="mt-3 text-sm text-(--warning)"
              >
                The token will be stored as plain text, because the server has no usable RAVNER_ENCRYPTION_KEY.
              </p>

              <div id="connection-fields" phx-update="ignore" class="mt-6 flex flex-col gap-5">
                <RavnerWeb.DS.field
                  :for={f <- @service.fields}
                  label={f.label}
                  for={"connection-#{f.name}"}
                  hint={f.hint}
                >
                  <input
                    id={"connection-#{f.name}"}
                    name={"values[#{f.name}]"}
                    type={if f.secret?, do: "password", else: f.type}
                    value={if not f.secret?, do: @values[f.name]}
                    required={f.required? and not Connections.secret_saved?(@service, f)}
                    placeholder={
                      if f.secret? and Connections.secret_saved?(@service, f),
                        do: "Saved. Leave empty to keep it.",
                        else: f.placeholder
                    }
                    autocomplete={if f.secret?, do: "new-password", else: "off"}
                    class="input-line"
                  />
                </RavnerWeb.DS.field>
              </div>

              <ul
                :if={@errors != []}
                id="connection-errors"
                role="alert"
                class="mt-4 text-sm text-(--danger)"
              >
                <li :for={error <- @errors}>{error}</li>
              </ul>
            </div>

            <div :if={@step in [:test, :save]} id={"wizard-#{@step}"}>
              <%!-- The form got shorter: focus brings the new step back into view. --%>
              <h2
                id={"wizard-#{@step}-title"}
                tabindex="-1"
                phx-mounted={JS.focus()}
                class="scroll-mt-64 font-display text-xl text-(--text-strong) focus:outline-none"
              >
                {if @step == :test, do: "Test the connection", else: "Save the connection"}
              </h2>
              <p :if={@step == :test} class="mt-2 text-sm text-(--muted)">{test_note(@service)}</p>
              <p :if={@state == :connected} class="mt-2 text-sm text-(--muted)">
                Saving replaces the current details of {@service.label}.
              </p>

              <%= if @step == :test and @recipient do %>
                <% {type, label} = @recipient %>
                <RavnerWeb.DS.field label={label} for="connection-to" class="mt-5">
                  <input id="connection-to" name="to" type={type} class="input-line" />
                </RavnerWeb.DS.field>
              <% end %>

              <p
                :if={@testing?}
                id="connection-testing"
                role="status"
                class="mt-4 text-sm text-(--muted)"
              >
                Testing. This can take up to a minute.
              </p>
              <%= if @result do %>
                <% {status, message} = @result %>
                <p
                  id="connection-result"
                  role={if status == :ok, do: "status", else: "alert"}
                  class={[
                    "mt-4 text-sm",
                    if(status == :ok, do: "text-(--success)", else: "text-(--danger)")
                  ]}
                >
                  {message}
                </p>
              <% end %>
            </div>

            <RavnerWeb.DS.form_actions class="mt-6">
              <%= if @step == :details do %>
                <RavnerWeb.DS.link_button navigate={~p"/admin/settings/connections"}>
                  Cancel
                </RavnerWeb.DS.link_button>
                <RavnerWeb.DS.button type="submit" variant={:primary} name="do" value="next">
                  Next
                </RavnerWeb.DS.button>
              <% else %>
                <RavnerWeb.DS.button id="connection-back" phx-click="back" disabled={@testing?}>
                  Back
                </RavnerWeb.DS.button>
              <% end %>
              <%= if @step == :test do %>
                <RavnerWeb.DS.button
                  type="submit"
                  variant={:primary}
                  name="do"
                  value="test"
                  disabled={@testing?}
                  class="order-last"
                >
                  {if @result, do: "Test again", else: "Test"}
                </RavnerWeb.DS.button>
                <RavnerWeb.DS.button type="submit" name="do" value="save" disabled={@testing?}>
                  Save without a working test
                </RavnerWeb.DS.button>
              <% end %>
              <RavnerWeb.DS.button
                :if={@step == :save}
                type="submit"
                variant={:primary}
                name="do"
                value="save"
              >
                Save
              </RavnerWeb.DS.button>
            </RavnerWeb.DS.form_actions>
          </form>
        </RavnerWeb.DS.card>
      </div>
    </Layouts.admin_shell>
    """
  end
end
