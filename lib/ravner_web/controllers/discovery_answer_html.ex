defmodule RavnerWeb.DiscoveryAnswerHTML do
  use RavnerWeb, :html

  alias Ravner.Inventory.DiscoveryLinks

  def show(assigns) do
    ~H"""
    <.page flash={@flash} title="One question">
      <p class="text-sm text-(--muted)">
        We are finding out what runs on our domains, and you may know this one.
      </p>
      <RavnerWeb.DS.card class="mt-6">
        <p class="font-semibold text-(--text-strong)">{@note.domain.name}</p>
        <p id="answer-statement" class="mt-2 text-sm text-(--text)">
          <span class="whitespace-pre-line">{@note.body}</span>
        </p>

        <form
          id="answer-form"
          action={~p"/answer/#{@token}"}
          method="post"
          class="mt-6 flex flex-col gap-5 border-t border-(--border) pt-5"
        >
          <input type="hidden" name="_csrf_token" value={Plug.CSRFProtection.get_csrf_token()} />
          <fieldset class="flex flex-col gap-3">
            <legend class="form-label mb-2">Is this right?</legend>
            <label
              :for={
                {value, label} <- [
                  {"yes", "Yes"},
                  {"no", "No"},
                  {"unsure", "Not sure, but I know something"}
                ]
              }
              class="flex items-center gap-3 text-sm text-(--text)"
            >
              <input
                type="radio"
                name="answer[choice]"
                value={value}
                checked={@choice == value}
                required
              />
              {label}
            </label>
          </fieldset>
          <RavnerWeb.DS.field label="Comment" for="answer-comment" hint="Optional for yes and no">
            <textarea
              id="answer-comment"
              name="answer[comment]"
              rows="3"
              maxlength={DiscoveryLinks.max_comment()}
              placeholder="What it is, who looks after it, who else would know"
              class="input-line py-2"
            >{@comment}</textarea>
          </RavnerWeb.DS.field>
          <p :if={@error} role="alert" class="text-sm text-(--danger)">{@error}</p>
          <RavnerWeb.DS.button type="submit" variant={:primary}>Send answer</RavnerWeb.DS.button>
        </form>
      </RavnerWeb.DS.card>
      <p class="mt-4 text-xs text-(--muted)">You can answer once. No account is needed.</p>
    </.page>
    """
  end

  def done(assigns) do
    ~H"""
    <.page flash={@flash} title="Thank you">
      <p class="text-sm text-(--muted)">Your answer is saved. You can close this page.</p>
    </.page>
    """
  end

  def closed(assigns) do
    ~H"""
    <.page flash={@flash} title="This link is not active">
      <p class="text-sm text-(--muted)">
        It was already used, has expired or was withdrawn. Ask the person who sent it for a new one.
      </p>
    </.page>
    """
  end

  attr :flash, :map, required: true
  attr :title, :string, required: true
  slot :inner_block, required: true

  # Never shows the menu of a signed-in user: the page belongs to the link, not the account.
  defp page(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="mx-auto max-w-xl px-6 py-16">
        <h1 class="mb-2 font-display text-3xl text-(--text-strong)">{@title}</h1>
        {render_slot(@inner_block)}
      </div>
    </Layouts.app>
    """
  end
end
