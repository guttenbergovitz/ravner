defmodule RavnerWeb.OwnershipLive.ApplicationForm do
  @moduledoc """
  Full-page enterprise Application onboarding and editing workbench (ADR 0018).

  Replaces the cramped creation modal with a structured 2-column form covering:
  - Identity, Classification & Criticality cards
  - Ownership & Technical Contacts (Primary Technical Owner + Backup Contact)
  - Infrastructure & Documentation
  - Searchable Code Repositories (existing + inline quick-add) & Domains wiring
  - Enterprise Architecture (Value Streams & Business Capabilities)
  - Live Governance Readiness & Summary sidebar
  """
  use RavnerWeb, :live_view

  alias Ravner.{Domains, Inventory}
  alias Ravner.Inventory.Application

  @app_types [
    {"Storefront / E-Commerce", "storefront"},
    {"Website / Marketing", "website"},
    {"API / Backend Service", "api"},
    {"CMS / Content Platform", "cms"},
    {"CRM", "crm"},
    {"PIM / Product Catalog", "pim"},
    {"ERP", "erp"},
    {"Customer / Partner Portal", "portal"},
    {"Integration Hub / Middleware", "integration_hub"}
  ]

  @lifecycle_states [
    {"Active", "active"},
    {"Priority", "priority"},
    {"Under Review", "under_review"},
    {"Planned", "planned"},
    {"Deprecated", "deprecated"},
    {"Decommissioned", "decommissioned"}
  ]

  @criticalities [
    %{
      value: "mission_critical",
      label: "Mission Critical",
      hint: "Direct revenue or legal impact; immediate escalation."
    },
    %{
      value: "tier_1",
      label: "Tier 1",
      hint: "Core customer-facing or key internal business workload."
    },
    %{
      value: "tier_2",
      label: "Tier 2",
      hint: "Important supporting system with moderate recovery window."
    },
    %{
      value: "operational",
      label: "Operational",
      hint: "Standard day-to-day operational tool or microsite."
    },
    %{
      value: "low",
      label: "Low",
      hint: "Internal utility, archive, or low-impact asset."
    }
  ]

  @code_custodies [
    {"Internal Team", "internal"},
    {"External Agency", "agency"},
    {"Hybrid (Internal + Agency)", "hybrid"},
    {"Third-Party Vendor / SaaS", "vendor"}
  ]

  @doc_statuses [
    {"Documented", "documented"},
    {"Partial", "partial"},
    {"Outdated", "outdated"},
    {"Undocumented", "undocumented"}
  ]

  @repo_kinds [
    {"Website", "website"},
    {"API / Backend", "api"},
    {"E-Commerce", "ecommerce"},
    {"CMS", "cms"},
    {"Portal", "portal"},
    {"App", "app"},
    {"Library", "library"},
    {"Config / IaC", "config"},
    {"Other", "other"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope

    {:ok,
     socket
     |> assign(:app_types, @app_types)
     |> assign(:lifecycle_states, @lifecycle_states)
     |> assign(:criticalities, @criticalities)
     |> assign(:code_custodies, @code_custodies)
     |> assign(:doc_statuses, @doc_statuses)
     |> assign(:repo_kinds, @repo_kinds)
     |> assign(:projects, Inventory.list_projects(scope: scope))
     |> assign(:people, Inventory.list_people(scope: scope))
     |> assign(:hosting_environments, Inventory.list_hosting_environments())
     |> assign(:network_accesses, Inventory.list_network_accesses())
     |> assign(:all_repositories, Inventory.list_all_repositories())
     |> assign(:all_domains, Domains.list_domains_filtered_all(scope: scope))
     |> assign(:value_streams, Inventory.list_value_streams())
     |> assign(:capabilities, Inventory.list_business_capabilities())
     |> assign(:repo_query, "")
     |> assign(:domain_query, "")
     |> assign(:inline_repo_url, "")
     |> assign(:inline_repo_kind, "website")
     |> assign(:inline_repo_error, nil)
     |> assign(:pending_new_repos, [])}
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :new, params) do
    initial_project_id = parse_int(params["project_id"])

    form_data = %{
      "name" => "",
      "slug" => "",
      "app_type" => "website",
      "lifecycle_state" => "active",
      "criticality" => "operational",
      "code_custody" => "internal",
      "custody_notes" => "",
      "documentation_status" => "undocumented",
      "description" => "",
      "notes" => "",
      "project_id" => if(initial_project_id, do: to_string(initial_project_id), else: ""),
      "technical_owner_id" => "",
      "backup_contact_id" => "",
      "hosting_environment_id" => "",
      "network_access_id" => ""
    }

    socket
    |> assign(:page_title, "Register Application")
    |> assign(:application, nil)
    |> assign(:form_data, form_data)
    |> assign(:form, to_form(Application.changeset(%Application{}, form_data)))
    |> assign(:selected_repo_ids, [])
    |> assign(:initial_repo_ids, [])
    |> assign(:selected_domain_ids, [])
    |> assign(:initial_domain_ids, [])
    |> assign(:selected_value_stream_ids, [])
    |> assign(:initial_value_stream_ids, [])
    |> assign(:selected_capability_ids, [])
    |> assign(:initial_capability_ids, [])
    |> assign(:return_to, return_path_for_new(initial_project_id))
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    app = Inventory.get_application!(id)
    app_repos = Inventory.list_application_repositories(app.id)
    app_domains = Inventory.list_application_domains(app.id)

    repo_ids = Enum.map(app_repos, & &1.id)
    domain_ids = Enum.map(app_domains, & &1.domain_id)
    vs_ids = Enum.map(app.value_streams || [], & &1.id)
    cap_ids = Enum.map(app.capabilities || [], & &1.id)

    form_data = %{
      "name" => app.name || "",
      "slug" => app.slug || "",
      "app_type" => app.app_type || "website",
      "lifecycle_state" => app.lifecycle_state || "active",
      "criticality" => app.criticality || "operational",
      "code_custody" => app.code_custody || "internal",
      "custody_notes" => app.custody_notes || "",
      "documentation_status" => app.documentation_status || "undocumented",
      "description" => app.description || "",
      "notes" => app.notes || "",
      "project_id" => id_to_string(app.project_id),
      "technical_owner_id" => id_to_string(app.technical_owner_id),
      "backup_contact_id" => id_to_string(app.backup_contact_id),
      "hosting_environment_id" => id_to_string(app.hosting_environment_id),
      "network_access_id" => id_to_string(app.network_access_id)
    }

    socket
    |> assign(:page_title, "Edit #{app.name}")
    |> assign(:application, app)
    |> assign(:form_data, form_data)
    |> assign(:form, to_form(Application.changeset(app, form_data)))
    |> assign(:selected_repo_ids, repo_ids)
    |> assign(:initial_repo_ids, repo_ids)
    |> assign(:selected_domain_ids, domain_ids)
    |> assign(:initial_domain_ids, domain_ids)
    |> assign(:selected_value_stream_ids, vs_ids)
    |> assign(:initial_value_stream_ids, vs_ids)
    |> assign(:selected_capability_ids, cap_ids)
    |> assign(:initial_capability_ids, cap_ids)
    |> assign(:return_to, ~p"/ownership/applications/#{app.id}")
  end

  # ── Form & Selector Events ──────────────────────────────────────────────────

  @impl true
  def handle_event("validate", %{"application" => params}, socket) do
    merged = Map.merge(socket.assigns.form_data, params)
    base = socket.assigns.application || %Application{}

    changeset =
      base
      |> Application.changeset(normalize_attrs(merged))
      |> Map.put(:action, :validate)

    {:noreply,
     socket
     |> assign(:form_data, merged)
     |> assign(:form, to_form(changeset))}
  end

  @impl true
  def handle_event("select_criticality", %{"value" => value}, socket) do
    merged = Map.put(socket.assigns.form_data, "criticality", value)
    base = socket.assigns.application || %Application{}

    {:noreply,
     socket
     |> assign(:form_data, merged)
     |> assign(:form, to_form(Application.changeset(base, normalize_attrs(merged))))}
  end

  @impl true
  def handle_event("filter_repos", %{"value" => query}, socket) do
    {:noreply, assign(socket, :repo_query, query)}
  end

  @impl true
  def handle_event("filter_domains", %{"value" => query}, socket) do
    {:noreply, assign(socket, :domain_query, query)}
  end

  @impl true
  def handle_event("toggle_repo", %{"id" => id}, socket) do
    {:noreply, update_id_selection(socket, :selected_repo_ids, String.to_integer(id))}
  end

  @impl true
  def handle_event("toggle_domain", %{"id" => id}, socket) do
    {:noreply, update_id_selection(socket, :selected_domain_ids, String.to_integer(id))}
  end

  @impl true
  def handle_event("toggle_value_stream", %{"id" => id}, socket) do
    {:noreply, update_id_selection(socket, :selected_value_stream_ids, String.to_integer(id))}
  end

  @impl true
  def handle_event("toggle_capability", %{"id" => id}, socket) do
    {:noreply, update_id_selection(socket, :selected_capability_ids, String.to_integer(id))}
  end

  @impl true
  def handle_event("update_inline_repo", params, socket) do
    url = Map.get(params, "inline_repo_url", socket.assigns.inline_repo_url)
    kind = Map.get(params, "inline_repo_kind", socket.assigns.inline_repo_kind)

    {:noreply,
     socket
     |> assign(:inline_repo_url, url)
     |> assign(:inline_repo_kind, kind)
     |> assign(:inline_repo_error, nil)}
  end

  @impl true
  def handle_event("queue_new_repo", _params, socket) do
    url = String.trim(socket.assigns.inline_repo_url || "")
    kind = socket.assigns.inline_repo_kind || "website"

    cond do
      url == "" ->
        {:noreply, assign(socket, :inline_repo_error, "Enter a repository URL first.")}

      not String.starts_with?(url, ["https://", "http://", "git@"]) ->
        {:noreply,
         assign(
           socket,
           :inline_repo_error,
           "URL must start with https://, http://, or git@."
         )}

      Enum.any?(socket.assigns.pending_new_repos, &(&1.url == url)) ->
        {:noreply, assign(socket, :inline_repo_error, "This repository URL is already queued.")}

      true ->
        entry = %{url: url, kind: kind, provider: detect_provider(url)}

        {:noreply,
         socket
         |> assign(:pending_new_repos, socket.assigns.pending_new_repos ++ [entry])
         |> assign(:inline_repo_url, "")
         |> assign(:inline_repo_error, nil)}
    end
  end

  @impl true
  def handle_event("remove_pending_repo", %{"url" => url}, socket) do
    remaining = Enum.reject(socket.assigns.pending_new_repos, &(&1.url == url))
    {:noreply, assign(socket, :pending_new_repos, remaining)}
  end

  @impl true
  def handle_event("save", %{"application" => params}, socket) do
    merged = Map.merge(socket.assigns.form_data, params)
    attrs = normalize_attrs(merged)
    actor = socket.assigns.current_scope.user

    case persist_application(socket.assigns.live_action, socket.assigns.application, attrs, actor) do
      {:ok, app} ->
        sync_wiring(app, socket.assigns, attrs, actor)

        msg =
          if socket.assigns.live_action == :new,
            do: "Application registered successfully.",
            else: "Application updated."

        {:noreply,
         socket
         |> put_flash(:info, msg)
         |> push_navigate(to: ~p"/ownership/applications/#{app.id}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         socket
         |> assign(:form_data, merged)
         |> assign(:form, to_form(Map.put(changeset, :action, :insert)))}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not save application.")}
    end
  end

  # ── Persistence & Wiring Sync ───────────────────────────────────────────────

  defp persist_application(:new, _app, attrs, actor) do
    Inventory.create_application(attrs, actor: actor)
  end

  defp persist_application(:edit, app, attrs, actor) do
    Inventory.update_application(app, attrs, actor: actor)
  end

  defp sync_wiring(app, assigns, attrs, actor) do
    created_repo_ids =
      create_pending_repositories(assigns.pending_new_repos, app, attrs, actor)

    target_repo_ids = Enum.uniq(assigns.selected_repo_ids ++ created_repo_ids)

    sync_diff(
      assigns.initial_repo_ids,
      target_repo_ids,
      &Inventory.link_application_repository(app.id, &1, actor: actor),
      &Inventory.unlink_application_repository(app.id, &1, actor: actor)
    )

    sync_diff(
      assigns.initial_domain_ids,
      assigns.selected_domain_ids,
      &Inventory.link_application_domain(app.id, &1, actor: actor),
      &Inventory.unlink_application_domain(app.id, &1, actor: actor)
    )

    sync_diff(
      assigns.initial_value_stream_ids,
      assigns.selected_value_stream_ids,
      &Inventory.create_application_value_stream(
        %{application_id: app.id, value_stream_id: &1},
        actor: actor
      ),
      &Inventory.delete_application_value_stream(app.id, &1, actor: actor)
    )

    sync_diff(
      assigns.initial_capability_ids,
      assigns.selected_capability_ids,
      &Inventory.create_application_capability(
        %{application_id: app.id, business_capability_id: &1},
        actor: actor
      ),
      &Inventory.delete_application_capability(app.id, &1, actor: actor)
    )
  end

  defp create_pending_repositories([], _app, _attrs, _actor), do: []

  defp create_pending_repositories(entries, app, attrs, actor) do
    first_domain_id = List.first(attrs["selected_domain_ids"] || [])

    Enum.flat_map(entries, fn entry ->
      repo_attrs = %{
        url: entry.url,
        kind: entry.kind,
        provider: entry.provider,
        project_id: app.project_id,
        domain_id: if(is_nil(app.project_id), do: first_domain_id, else: nil),
        technical_owner_id: app.technical_owner_id
      }

      case Inventory.create_project_repository(repo_attrs, actor: actor) do
        {:ok, repo} -> [repo.id]
        {:error, _} -> []
      end
    end)
  end

  defp sync_diff(initial_ids, target_ids, add_fun, remove_fun) do
    to_add = target_ids -- initial_ids
    to_remove = initial_ids -- target_ids

    Enum.each(to_add, add_fun)
    Enum.each(to_remove, remove_fun)
  end

  # ── Template Helpers ────────────────────────────────────────────────────────

  def filtered_repositories(repos, query) do
    q = query |> String.trim() |> String.downcase()

    repos
    |> Enum.filter(fn repo ->
      q == "" or
        String.contains?(String.downcase(repo.url || ""), q) or
        String.contains?(String.downcase(repo.kind || ""), q) or
        String.contains?(String.downcase(repo.provider || ""), q)
    end)
    |> Enum.take(25)
  end

  def filtered_domains(domains, query) do
    q = query |> String.trim() |> String.downcase()

    domains
    |> Enum.filter(fn dom ->
      q == "" or String.contains?(String.downcase(dom.name || ""), q)
    end)
    |> Enum.take(25)
  end

  def find_by_id(list, id_str) do
    case parse_int(id_str) do
      nil -> nil
      id -> Enum.find(list, &(&1.id == id))
    end
  end

  def readiness_items(form_data, selected_repo_ids, pending_new_repos, selected_domain_ids) do
    [
      %{label: "Project assigned", done?: present?(form_data["project_id"])},
      %{label: "Technical Owner assigned", done?: present?(form_data["technical_owner_id"])},
      %{label: "Hosting Environment", done?: present?(form_data["hosting_environment_id"])},
      %{label: "Code Custody defined", done?: present?(form_data["code_custody"])},
      %{
        label: "Repository or Domain wired",
        done?: selected_repo_ids != [] or pending_new_repos != [] or selected_domain_ids != []
      }
    ]
  end

  def preview_slug(form_data) do
    explicit = String.trim(form_data["slug"] || "")
    if explicit != "", do: explicit, else: slugify(form_data["name"] || "")
  end

  def person_label(person) do
    base = "#{person.first_name} #{person.last_name}"
    if person.title && person.title != "", do: "#{base} — #{person.title}", else: base
  end

  def project_label(project) do
    if match?(%Ravner.Inventory.Organization{}, project.organization) do
      "#{project.name} (#{project.organization.name})"
    else
      project.name
    end
  end

  def short_repo_name(url) when is_binary(url) do
    url
    |> String.replace(~r{^https?://}, "")
    |> String.replace(~r{^git@}, "")
    |> String.trim_trailing(".git")
  end

  def short_repo_name(_), do: "—"

  # ── Private Helpers ─────────────────────────────────────────────────────────

  defp update_id_selection(socket, key, id) do
    current = Map.get(socket.assigns, key, [])
    updated = if id in current, do: List.delete(current, id), else: current ++ [id]
    assign(socket, key, updated)
  end

  defp normalize_attrs(params) do
    name = String.trim(params["name"] || "")
    raw_slug = String.trim(params["slug"] || "")
    slug = if raw_slug == "", do: slugify(name), else: raw_slug

    %{
      "name" => name,
      "slug" => slug,
      "app_type" => params["app_type"] || "website",
      "lifecycle_state" => params["lifecycle_state"] || "active",
      "criticality" => params["criticality"] || "operational",
      "code_custody" => params["code_custody"] || "internal",
      "custody_notes" => blank_to_nil(params["custody_notes"]),
      "documentation_status" => params["documentation_status"] || "undocumented",
      "description" => blank_to_nil(params["description"]),
      "notes" => blank_to_nil(params["notes"]),
      "project_id" => parse_int(params["project_id"]),
      "technical_owner_id" => parse_int(params["technical_owner_id"]),
      "backup_contact_id" => parse_int(params["backup_contact_id"]),
      "hosting_environment_id" => parse_int(params["hosting_environment_id"]),
      "network_access_id" => parse_int(params["network_access_id"])
    }
  end

  defp slugify(""), do: ""

  defp slugify(name) do
    name
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
  end

  defp detect_provider(url) do
    down = String.downcase(url)

    cond do
      String.contains?(down, "github.com") -> "github"
      String.contains?(down, "gitlab") -> "gitlab"
      String.contains?(down, "bitbucket") -> "bitbucket"
      String.contains?(down, "dev.azure.com") -> "azure_devops"
      true -> "other"
    end
  end

  defp return_path_for_new(nil), do: ~p"/ownership/landscape"
  defp return_path_for_new(project_id), do: ~p"/ownership/projects/#{project_id}?tab=landscape"

  defp present?(val) when is_binary(val), do: String.trim(val) != ""
  defp present?(nil), do: false
  defp present?(_), do: true

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(val) when is_binary(val) do
    trimmed = String.trim(val)
    if trimmed == "", do: nil, else: trimmed
  end

  defp parse_int(nil), do: nil
  defp parse_int(""), do: nil
  defp parse_int(id) when is_integer(id), do: id

  defp parse_int(id) when is_binary(id) do
    case Integer.parse(String.trim(id)) do
      {int, ""} -> int
      _ -> nil
    end
  end

  defp id_to_string(nil), do: ""
  defp id_to_string(id), do: to_string(id)

  defp summary_criticality_tone(c) when c in ["mission_critical", "tier_1"], do: :danger
  defp summary_criticality_tone(_), do: :neutral
end
