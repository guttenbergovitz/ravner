defmodule RavnerWeb.UnassignedRepos do
  @moduledoc """
  Tells a domain page about repositories of its project that no domain claims (ADR 0012).
  Their findings are not the domain's, but they must not disappear from view.
  """
  use RavnerWeb, :html

  @doc "Whether any of these repositories has a vulnerability or an exposed secret."
  def findings?(repos), do: Enum.any?(repos, &(&1.vulnerabilities != %{} or &1.secrets > 0))

  attr :project_id, :integer, default: nil
  attr :repos, :list, required: true

  def notice(assigns) do
    ~H"""
    <div
      :if={@repos != []}
      id="unassigned-repositories"
      class="card-line mb-4 p-4 border border-(--border) rounded-lg"
    >
      <h3 class="text-sm font-medium text-(--text-strong)">
        Other repositories in this project
      </h3>
      <p class="text-xs font-normal text-(--muted) mt-1">
        Not assigned to any domain, so their findings are not counted for this one.
      </p>
      <ul class="text-xs mt-2 space-y-1">
        <li :for={entry <- @repos} class="flex flex-wrap items-baseline gap-x-2">
          <RavnerWeb.DS.text_link navigate={
            ~p"/ownership/projects/#{@project_id}?tab=repositories&repo=#{entry.repository.id}"
          }>
            {repo_name(entry.repository)}
          </RavnerWeb.DS.text_link>
          <span class="text-(--muted)">{describe(entry)}</span>
        </li>
      </ul>
    </div>
    """
  end

  defp repo_name(%{url: url}), do: url |> String.trim_trailing("/") |> Path.basename()

  defp describe(%{scanned?: false, vulnerabilities: v, secrets: 0}) when v == %{},
    do: "not scanned yet"

  defp describe(%{vulnerabilities: v, secrets: 0}) when v == %{}, do: "no findings"

  defp describe(%{vulnerabilities: vulns, secrets: secrets}) do
    total = vulns |> Map.values() |> Enum.sum()

    worst =
      for severity <- ["critical", "high"], count = vulns[severity], do: "#{count} #{severity}"

    [
      total > 0 &&
        "#{total} #{plural(total, "vulnerability", "vulnerabilities")}" <>
          if(worst == [], do: "", else: " (#{Enum.join(worst, ", ")})"),
      secrets > 0 && "#{secrets} exposed #{plural(secrets, "secret", "secrets")}"
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  defp plural(1, one, _many), do: one
  defp plural(_, _one, many), do: many
end
