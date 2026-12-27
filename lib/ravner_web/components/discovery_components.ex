defmodule RavnerWeb.DiscoveryComponents do
  @moduledoc "Notes about what people know, shown on domain and application pages."
  use RavnerWeb, :html

  attr :notes, :list, required: true
  slot :actions, doc: "Buttons of one note"

  def discovery_notes(assigns) do
    ~H"""
    <ul class="flex flex-col divide-y divide-(--border)">
      <li :for={note <- @notes} id={"discovery-note-#{note.id}"} class="flex flex-col gap-1.5 py-3">
        <div class="flex flex-wrap items-start justify-between gap-3">
          <p class="min-w-0 flex-1 whitespace-pre-line text-sm text-(--text-strong)">{note.body}</p>
          <RavnerWeb.DS.status_badge tone={certainty_tone(note.certainty)}>
            {certainty_label(note.certainty)}
          </RavnerWeb.DS.status_badge>
        </div>
        <div class="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-(--muted)">
          <span>
            Source:
            <%= cond do %>
              <% note.source_person -> %>
                <RavnerWeb.DS.text_link navigate={~p"/ownership/people/#{note.source_person.id}"}>
                  {note.source_name}
                </RavnerWeb.DS.text_link>
              <% note.source_name -> %>
                {note.source_name}
              <% true -> %>
                not given
            <% end %>
          </span>
          <span>
            Recorded {date(note.inserted_at)}{by(note.recorded_by)}
          </span>
          <span :if={note.confirmed_at}>
            {certainty_label(note.certainty)} {date(note.confirmed_at)}{answered_by(note)}
          </span>
          {render_slot(@actions, note)}
        </div>
        <p
          :if={note.link_answered_at}
          id={"discovery-link-answer-#{note.id}"}
          class="text-sm text-(--text)"
        >
          <span class="text-xs text-(--muted)">
            Answer by link, {date(note.link_answered_at)}{if note.link_comment, do: ":", else: ""}
          </span>
          <span class="whitespace-pre-line">{note.link_comment}</span>
        </p>
      </li>
    </ul>
    """
  end

  attr :organization, :any, required: true, doc: "Organization, nil or not loaded"

  def maintained_by(assigns) do
    ~H"""
    <span :if={match?(%{id: _}, @organization)} class="text-xs text-(--muted)">
      Maintained by
      <RavnerWeb.DS.text_link navigate={
        ~p"/ownership/organizations/#{@organization.id}?tab=maintains"
      }>
        {@organization.display_name || @organization.name}
      </RavnerWeb.DS.text_link>
      ({@organization.type})
    </span>
    """
  end

  @doc "Certainty of the link between a domain and an application, from the notes naming it."
  def application_certainty(notes, application_id) do
    case for n <- notes, n.application_id == application_id, do: n.certainty do
      [] -> "no_source"
      found -> Enum.find(["confirmed", "denied"], "assumed", &(&1 in found))
    end
  end

  def certainty_label("confirmed"), do: "Confirmed"
  def certainty_label("assumed"), do: "Assumed"
  def certainty_label("denied"), do: "Denied"
  def certainty_label("no_source"), do: "No source recorded"

  def certainty_tone("confirmed"), do: :success
  def certainty_tone("assumed"), do: :warning
  def certainty_tone("denied"), do: :danger
  def certainty_tone(_), do: :neutral

  defp date(at), do: Calendar.strftime(at, "%Y-%m-%d")

  # Whoever had the link answered; that is weaker than a signed-in user.
  defp answered_by(%{confirmed_at: at, link_answered_at: at}), do: " by link"
  defp answered_by(note), do: by(note.confirmed_by)

  defp by(%{email: email}), do: " by #{email}"
  defp by(_), do: ""
end
