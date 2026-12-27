defmodule RavnerWeb.OwnershipLive.ApplicationShow do
  @moduledoc """
  Dedicated management view for an individual Application / Digital Asset workload.
  Supports editing metadata, attaching/detaching domains, provisioning datastores,
  linking external services, evaluating regulatory architecture constraints,
  and reviewing paper trail audit history.
  """
  use RavnerWeb, :live_view

  alias Ravner.Accounts.ScopeResolver
  alias Ravner.Architecture.{D2Serializer, MermaidSerializer, TopologyGraph}
  alias Ravner.DeliverySettings
  alias Ravner.Domains
  alias Ravner.Integrations.IssueTracker
  alias Ravner.Inventory
  alias Ravner.Inventory.ArchitectureConstraint
  alias Ravner.Inventory.Datastore
  alias Ravner.Inventory.InfrastructureNode
  alias RavnerWeb.Components.ApplicationModals
  alias RavnerWeb.OwnershipLive.ApplicationShowTabs

  @impl true
  def mount(%{"id" => id} = params, session, socket) do
    if Inventory.record_exists?(Ravner.Inventory.Application, id) do
      do_mount(params, session, socket)
    else
      {:ok,
       socket
       |> put_flash(:error, "Application not found.")
       |> push_navigate(to: ~p"/ownership")}
    end
  end

  defp do_mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns[:current_scope]
    app = Inventory.get_application!(id)

    can_manage? =
      is_nil(scope) or scope.admin? or scope.editor? or
        (app.project_id && ScopeResolver.can_manage_project?(scope, app.project_id))

    hosting_environments = Inventory.list_hosting_environments()
    all_services = Inventory.list_external_services()
    all_repositories = Inventory.list_all_repositories()
    all_applications = Inventory.list_applications()
    upstream_deps = Inventory.list_upstream_dependencies(app.id)
    downstream_deps = Inventory.list_downstream_dependencies(app.id)
    all_value_streams = Inventory.list_value_streams()
    all_capabilities = Inventory.list_business_capabilities()
    candidate_domains = Domains.list_domains_filtered_all()
    versions = Inventory.list_application_versions(app.id)

    {:ok,
     socket
     |> assign(:page_title, app.name)
     |> assign(:app, app)
     |> assign(:can_manage?, can_manage?)
     |> assign(:hosting_environments, hosting_environments)
     |> assign(:all_services, all_services)
     |> assign(:all_repositories, all_repositories)
     |> assign(:all_applications, all_applications)
     |> assign(:upstream_deps, upstream_deps)
     |> assign(:downstream_deps, downstream_deps)
     |> assign(:all_value_streams, all_value_streams)
     |> assign(:all_capabilities, all_capabilities)
     |> assign(:candidate_domains, candidate_domains)
     |> assign(:versions_count, length(versions))
     |> stream(:versions, versions)
     |> assign(:quick_readiness_gaps, compute_quick_readiness_gaps(app))
     |> assign(
       :discovery_notes,
       Inventory.list_discovery_notes_for_application(
         app.id,
         Enum.map(app.domains || [], & &1.id)
       )
     )
     |> assign(:current_tab, "overview")
     |> assign(:topology_graph, nil)
     |> assign(:topology_layers, [
       "governance",
       "domains",
       "infrastructure",
       "repositories",
       "dependencies"
     ])
     |> assign(:topology_direction, "LR")
     |> assign(:selected_topology_node, nil)
     |> assign(:gap_tickets, %{})
     |> assign(:active_ticket_provider, nil)
     # Modals state
     |> assign(:editing_metadata?, false)
     |> assign(:adding_datastore?, false)
     |> assign(:adding_infrastructure_node?, false)
     |> assign(:adding_domain?, false)
     |> assign(:linking_service?, false)
     |> assign(:linking_dependency?, false)
     |> assign(:linking_repository?, false)
     |> assign(:adding_doc_link?, false)
     |> assign(:adding_constraint?, false)
     |> assign(:linking_value_stream?, false)
     |> assign(:linking_capability?, false)
     |> assign(:domain_search_query, "")
     |> assign(:repo_search_query, "")
     |> assign(:repo_link_role, "primary")
     # Forms
     |> assign_app_edit_form(app)
     |> assign_datastore_form()
     |> assign_infrastructure_node_form()
     |> assign_constraint_form()}
  end

  @impl true
  def handle_params(params, _url, socket) do
    tab = Map.get(params, "tab", "overview")

    socket =
      socket
      |> assign(:current_tab, tab)
      |> maybe_load_topology_graph(tab)

    {:noreply, socket}
  end

  defp maybe_load_topology_graph(socket, "topology") do
    socket =
      if is_nil(socket.assigns.topology_graph) do
        assign(
          socket,
          :topology_graph,
          TopologyGraph.build_for_application(socket.assigns.app.id)
        )
      else
        socket
      end

    tickets =
      "application"
      |> IssueTracker.list_tickets_for_target(socket.assigns.app.id)
      |> Map.new(&{&1.finding_ref, &1})

    tracker_status = DeliverySettings.issue_tracker_status()

    provider =
      cond do
        tracker_status.jira.ready? -> "jira"
        tracker_status.github.ready? -> "github"
        true -> nil
      end

    socket
    |> assign(:gap_tickets, tickets)
    |> assign(:active_ticket_provider, provider)
  end

  defp maybe_load_topology_graph(socket, _tab), do: socket

  defp compute_quick_readiness_gaps(app) do
    critical? = app.criticality in ["mission_critical", "tier_1"]

    [
      if(critical? and is_nil(app.technical_owner_id),
        do: "Missing Technical Owner on critical application"
      ),
      if(critical? and app.documentation_status in [nil, "undocumented"],
        do: "Critical application is undocumented"
      ),
      if(app.code_custody == "agency" and app.documentation_status != "documented",
        do: "Agency-custody code lacks full handover documentation"
      ),
      if(is_nil(app.project_id), do: "Application is not assigned to a Project")
    ]
    |> Enum.reject(&is_nil/1)
  end

  @impl true
  def handle_event("create_gap_ticket", %{"code" => code, "message" => message}, socket) do
    app = socket.assigns.app
    provider = socket.assigns.active_ticket_provider
    user_id = socket.assigns[:current_scope] && socket.assigns.current_scope.user.id

    cond do
      not socket.assigns.can_manage? ->
        {:noreply, put_flash(socket, :error, "You do not have permission to create tickets.")}

      is_nil(provider) ->
        {:noreply, put_flash(socket, :error, "No issue tracker is configured.")}

      true ->
        attrs = %{
          target_type: "application",
          target_id: app.id,
          finding_ref: code,
          title: "[#{app.name}] #{message}",
          description:
            "Readiness gap detected by Ravner for application #{app.name} (#{app.slug}): #{message}"
        }

        case IssueTracker.create_ticket(provider, attrs, created_by_id: user_id) do
          {:ok, ticket} ->
            tickets = Map.put(socket.assigns.gap_tickets, code, ticket)

            {:noreply,
             socket
             |> assign(:gap_tickets, tickets)
             |> put_flash(
               :info,
               "Created #{String.upcase(provider)} ticket #{ticket.external_key}."
             )}

          {:error, reason} ->
            {:noreply, put_flash(socket, :error, "Failed to create ticket: #{inspect(reason)}")}
        end
    end
  end

  # ─── Topology Graph Events ──────────────────────────────────────────────────

  @impl true
  def handle_event("topology_toggle_layer", %{"layer" => layer}, socket) do
    layers = socket.assigns.topology_layers

    updated_layers =
      if layer in layers do
        List.delete(layers, layer)
      else
        layers ++ [layer]
      end

    {:noreply,
     socket
     |> assign(:topology_layers, updated_layers)
     |> push_event("topology_update", %{
       layers: updated_layers,
       direction: socket.assigns.topology_direction
     })}
  end

  @impl true
  def handle_event("topology_set_direction", %{"direction" => dir}, socket)
      when dir in ["LR", "TB"] do
    {:noreply,
     socket
     |> assign(:topology_direction, dir)
     |> push_event("topology_update", %{
       layers: socket.assigns.topology_layers,
       direction: dir
     })}
  end

  @impl true
  def handle_event("topology_fit", _params, socket) do
    {:noreply, push_event(socket, "topology_fit", %{})}
  end

  @impl true
  def handle_event("topology_zoom_in", _params, socket) do
    {:noreply, push_event(socket, "topology_zoom", %{factor: 1.25})}
  end

  @impl true
  def handle_event("topology_zoom_out", _params, socket) do
    {:noreply, push_event(socket, "topology_zoom", %{factor: 0.8})}
  end

  @impl true
  def handle_event("topology_select_node", %{"id" => nil}, socket) do
    {:noreply, assign(socket, :selected_topology_node, nil)}
  end

  def handle_event("topology_select_node", %{"id" => node_id}, socket) do
    node =
      case socket.assigns.topology_graph do
        %{nodes: nodes} -> Enum.find(nodes, &(&1.id == node_id))
        _ -> nil
      end

    {:noreply, assign(socket, :selected_topology_node, node)}
  end

  @impl true
  def handle_event("topology_export_d2", _params, socket) do
    graph =
      socket.assigns.topology_graph || TopologyGraph.build_for_application(socket.assigns.app.id)

    content = D2Serializer.serialize_graph(graph)

    {:noreply,
     push_event(socket, "topology_download_text", %{
       filename: "#{socket.assigns.app.slug}-topology.d2",
       content: content,
       mime: "text/plain;charset=utf-8;"
     })}
  end

  @impl true
  def handle_event("topology_export_mermaid", _params, socket) do
    graph =
      socket.assigns.topology_graph || TopologyGraph.build_for_application(socket.assigns.app.id)

    content = MermaidSerializer.serialize_graph(graph)

    {:noreply,
     push_event(socket, "topology_download_text", %{
       filename: "#{socket.assigns.app.slug}-topology.mmd",
       content: content,
       mime: "text/plain;charset=utf-8;"
     })}
  end

  @impl true
  def handle_event("topology_export_png", _params, socket) do
    {:noreply,
     push_event(socket, "topology_export_png", %{
       filename: "#{socket.assigns.app.slug}-topology.png"
     })}
  end

  # ─── Modals Visibility Events ───────────────────────────────────────────────

  @impl true
  def handle_event("open_edit_metadata", _params, socket) do
    {:noreply, assign(socket, :editing_metadata?, true)}
  end

  @impl true
  def handle_event("close_edit_metadata", _params, socket) do
    {:noreply, assign(socket, :editing_metadata?, false)}
  end

  @impl true
  def handle_event("open_add_datastore", _params, socket) do
    {:noreply, assign(socket, :adding_datastore?, true)}
  end

  @impl true
  def handle_event("close_add_datastore", _params, socket) do
    {:noreply, assign(socket, :adding_datastore?, false)}
  end

  @impl true
  def handle_event("open_add_infrastructure_node", _params, socket) do
    {:noreply, assign(socket, :adding_infrastructure_node?, true)}
  end

  @impl true
  def handle_event("close_add_infrastructure_node", _params, socket) do
    {:noreply, assign(socket, :adding_infrastructure_node?, false)}
  end

  @impl true
  def handle_event("open_add_domain", _params, socket) do
    {:noreply, assign(socket, :adding_domain?, true)}
  end

  @impl true
  def handle_event("close_add_domain", _params, socket) do
    {:noreply, assign(socket, :adding_domain?, false)}
  end

  @impl true
  def handle_event("open_add_doc_link", _params, socket) do
    {:noreply, assign(socket, :adding_doc_link?, true)}
  end

  @impl true
  def handle_event("close_add_doc_link", _params, socket) do
    {:noreply, assign(socket, :adding_doc_link?, false)}
  end

  @impl true
  def handle_event("save_doc_link", %{"title" => title, "url" => url, "kind" => kind}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.create_application_documentation_link(
             %{
               application_id: app.id,
               title: String.trim(title),
               url: String.trim(url),
               kind: kind
             },
             actor: actor
           ) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:adding_doc_link?, false)
           |> put_flash(:info, "Documentation link added.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to add documentation link.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied.")}
    end
  end

  @impl true
  def handle_event("delete_doc_link", %{"link_id" => link_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.delete_application_documentation_link(String.to_integer(link_id),
             actor: actor
           ) do
        :ok ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "Documentation link removed.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to remove documentation link.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied.")}
    end
  end

  @impl true
  def handle_event("open_link_service", _params, socket) do
    {:noreply, assign(socket, :linking_service?, true)}
  end

  @impl true
  def handle_event("close_link_service", _params, socket) do
    {:noreply, assign(socket, :linking_service?, false)}
  end

  @impl true
  def handle_event("open_link_dependency", _params, socket) do
    {:noreply, assign(socket, :linking_dependency?, true)}
  end

  @impl true
  def handle_event("close_link_dependency", _params, socket) do
    {:noreply, assign(socket, :linking_dependency?, false)}
  end

  @impl true
  def handle_event(
        "link_dependency",
        %{"target_application_id" => target_id, "dependency_type" => dep_type} = params,
        socket
      ) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app
      notes = params |> Map.get("notes", "") |> String.trim()
      notes = if notes == "", do: nil, else: notes

      case Inventory.link_application_dependency(app.id, String.to_integer(target_id),
             dependency_type: dep_type,
             notes: notes,
             actor: actor
           ) do
        {:ok, _} ->
          {:noreply,
           socket
           |> assign(:upstream_deps, Inventory.list_upstream_dependencies(app.id))
           |> assign(:linking_dependency?, false)
           |> put_flash(:info, "Application dependency linked.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to link application dependency.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied.")}
    end
  end

  @impl true
  def handle_event("unlink_dependency", %{"dependency_id" => dep_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.unlink_application_dependency(String.to_integer(dep_id), actor: actor) do
        :ok ->
          {:noreply,
           socket
           |> assign(:upstream_deps, Inventory.list_upstream_dependencies(app.id))
           |> put_flash(:info, "Application dependency removed.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to remove application dependency.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied.")}
    end
  end

  @impl true
  def handle_event("open_link_repository", _params, socket) do
    {:noreply, assign(socket, :linking_repository?, true)}
  end

  @impl true
  def handle_event("close_link_repository", _params, socket) do
    {:noreply, assign(socket, :linking_repository?, false)}
  end

  @impl true
  def handle_event("search_link_repositories", %{"q" => query}, socket) do
    {:noreply, assign(socket, :repo_search_query, query)}
  end

  @impl true
  def handle_event("select_repo_link_role", %{"role" => role}, socket) do
    {:noreply, assign(socket, :repo_link_role, role)}
  end

  @impl true
  def handle_event("link_repository", %{"repository_id" => repo_id} = params, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app
      role = Map.get(params, "role", socket.assigns[:repo_link_role] || "primary")

      case Inventory.link_application_repository(app.id, String.to_integer(repo_id),
             role: role,
             actor: actor
           ) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:linking_repository?, false)
           |> assign(:repo_search_query, "")
           |> put_flash(:info, "Repository linked to #{app.name}.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to link repository.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied.")}
    end
  end

  @impl true
  def handle_event("unlink_repository", %{"repository_id" => repo_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.unlink_application_repository(app.id, String.to_integer(repo_id),
             actor: actor
           ) do
        :ok ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "Repository unlinked from #{app.name}.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to unlink repository.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Permission denied.")}
    end
  end

  @impl true
  def handle_event("open_add_constraint", _params, socket) do
    {:noreply, assign(socket, :adding_constraint?, true)}
  end

  @impl true
  def handle_event("close_add_constraint", _params, socket) do
    {:noreply, assign(socket, :adding_constraint?, false)}
  end

  @impl true
  def handle_event("open_link_value_stream", _params, socket) do
    {:noreply, assign(socket, :linking_value_stream?, true)}
  end

  @impl true
  def handle_event("close_link_value_stream", _params, socket) do
    {:noreply, assign(socket, :linking_value_stream?, false)}
  end

  @impl true
  def handle_event("open_link_capability", _params, socket) do
    {:noreply, assign(socket, :linking_capability?, true)}
  end

  @impl true
  def handle_event("close_link_capability", _params, socket) do
    {:noreply, assign(socket, :linking_capability?, false)}
  end

  # ─── Form Handlers & Mutations ─────────────────────────────────────────────

  @impl true
  def handle_event("validate_app_edit", %{"application" => params}, socket) do
    form =
      socket.assigns.app_edit_form
      |> AshPhoenix.Form.validate(params)
      |> to_form()

    {:noreply, assign(socket, :app_edit_form, form)}
  end

  @impl true
  def handle_event("save_app_edit", %{"application" => params}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.update_application(app, params, actor: actor) do
        {:ok, updated_app} ->
          refreshed = Inventory.get_application!(updated_app.id)
          versions = Inventory.list_application_versions(refreshed.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:editing_metadata?, false)
           |> assign_app_edit_form(refreshed)
           |> assign(:versions_count, length(versions))
           |> stream(:versions, versions, reset: true)
           |> put_flash(:info, "Application details updated successfully.")}

        {:error, changeset} ->
          {:noreply, assign(socket, :app_edit_form, to_form(changeset, as: :application))}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized to edit this application.")}
    end
  end

  @impl true
  def handle_event("search_domain_candidates", %{"query" => query}, socket) do
    {:noreply, assign(socket, :domain_search_query, query)}
  end

  @impl true
  def handle_event("attach_domain", %{"domain_id" => domain_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app
      domain = Domains.get_domain!(domain_id)

      case Inventory.link_application_domain(app.id, domain.id, actor: actor) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:adding_domain?, false)
           |> put_flash(:info, "Domain #{domain.name} attached to #{app.name}.")}

        {:error, _reason} ->
          {:noreply, put_flash(socket, :error, "Failed to attach domain.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("detach_domain", %{"domain_id" => domain_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app
      domain = Domains.get_domain!(domain_id)

      case Inventory.unlink_application_domain(app.id, domain.id, actor: actor) do
        :ok ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "Domain detached.")}

        {:error, _reason} ->
          {:noreply, put_flash(socket, :error, "Failed to detach domain.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("save_datastore", %{"datastore" => params}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      params_with_app =
        params
        |> Map.put("application_id", app.id)
        |> then(fn p ->
          if Map.get(p, "slug", "") == "" do
            slug =
              p
              |> Map.get("name", "db")
              |> String.downcase()
              |> String.replace(~r/[^a-z0-9]+/, "-")
              |> String.trim("-")

            Map.put(p, "slug", "#{app.slug}-#{slug}")
          else
            p
          end
        end)

      case Inventory.create_datastore(params_with_app, actor: actor) do
        {:ok, _datastore} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:adding_datastore?, false)
           |> assign_datastore_form()
           |> put_flash(:info, "Datastore provisioned successfully.")}

        {:error, changeset} ->
          {:noreply, assign(socket, :datastore_form, to_form(changeset, as: :datastore))}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("delete_datastore", %{"id" => ds_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app
      ds = Inventory.get_datastore!(ds_id)

      case Inventory.delete_datastore(ds, actor: actor) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "Datastore removed.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to remove datastore.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("save_infrastructure_node", %{"infrastructure_node" => params}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      params_with_app =
        params
        |> Map.put("application_id", app.id)
        |> then(fn p ->
          if Map.get(p, "slug", "") == "" do
            slug =
              p
              |> Map.get("name", "node")
              |> String.downcase()
              |> String.replace(~r/[^a-z0-9]+/, "-")
              |> String.trim("-")

            Map.put(p, "slug", "#{app.slug}-#{slug}-#{System.unique_integer([:positive])}")
          else
            p
          end
        end)

      case Inventory.create_infrastructure_node(params_with_app, actor: actor) do
        {:ok, _node} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:adding_infrastructure_node?, false)
           |> assign_infrastructure_node_form()
           |> put_flash(:info, "Infrastructure node added.")}

        {:error, changeset} ->
          {:noreply,
           assign(
             socket,
             :infrastructure_node_form,
             to_form(changeset, as: :infrastructure_node)
           )}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("delete_infrastructure_node", %{"id" => node_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app
      node = Inventory.get_infrastructure_node!(node_id)

      case Inventory.delete_infrastructure_node(node, actor: actor) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "Infrastructure node removed.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to remove infrastructure node.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("link_external_service", %{"service_id" => service_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.create_application_external_service(
             %{
               application_id: app.id,
               external_service_id: String.to_integer(service_id),
               integration_type: "api"
             },
             actor: actor
           ) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:linking_service?, false)
           |> put_flash(:info, "External service linked.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to link external service.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("unlink_external_service", %{"service_id" => service_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.delete_application_external_service(
             app.id,
             String.to_integer(service_id),
             actor: actor
           ) do
        :ok ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "External service unlinked.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to unlink external service.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("link_value_stream", %{"value_stream_id" => vs_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.create_application_value_stream(
             %{application_id: app.id, value_stream_id: String.to_integer(vs_id)},
             actor: actor
           ) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:linking_value_stream?, false)
           |> put_flash(:info, "Value stream linked.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to link value stream.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("unlink_value_stream", %{"value_stream_id" => vs_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.delete_application_value_stream(
             app.id,
             String.to_integer(vs_id),
             actor: actor
           ) do
        :ok ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "Value stream unlinked.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to unlink value stream.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("link_capability", %{"capability_id" => cap_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.create_application_capability(
             %{application_id: app.id, business_capability_id: String.to_integer(cap_id)},
             actor: actor
           ) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:linking_capability?, false)
           |> put_flash(:info, "Capability linked.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to link capability.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("unlink_capability", %{"capability_id" => cap_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      case Inventory.delete_application_capability(
             app.id,
             String.to_integer(cap_id),
             actor: actor
           ) do
        :ok ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "Capability unlinked.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to unlink capability.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("save_constraint", %{"architecture_constraint" => params}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app

      params_with_app = Map.put(params, "application_id", app.id)

      case Inventory.create_architecture_constraint(params_with_app, actor: actor) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> assign(:adding_constraint?, false)
           |> assign_constraint_form()
           |> put_flash(:info, "Architecture constraint policy registered.")}

        {:error, changeset} ->
          {:noreply,
           assign(socket, :constraint_form, to_form(changeset, as: :architecture_constraint))}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  @impl true
  def handle_event("delete_constraint", %{"id" => constraint_id}, socket) do
    if socket.assigns.can_manage? do
      actor = get_actor(socket)
      app = socket.assigns.app
      constraint = Inventory.get_architecture_constraint!(constraint_id)

      case Inventory.delete_architecture_constraint(constraint, actor: actor) do
        {:ok, _} ->
          refreshed = Inventory.get_application!(app.id)

          {:noreply,
           socket
           |> assign(:app, refreshed)
           |> put_flash(:info, "Policy constraint deleted.")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Failed to delete constraint.")}
      end
    else
      {:noreply, put_flash(socket, :error, "Unauthorized.")}
    end
  end

  # ─── Helpers ───────────────────────────────────────────────────────────────

  defp get_actor(socket) do
    if socket.assigns[:current_scope], do: socket.assigns.current_scope.user, else: nil
  end

  defp assign_app_edit_form(socket, app) do
    form =
      AshPhoenix.Form.for_update(app, :update,
        as: "application",
        actor: get_actor(socket)
      )
      |> to_form()

    assign(socket, :app_edit_form, form)
  end

  defp assign_datastore_form(socket) do
    form =
      AshPhoenix.Form.for_create(Datastore, :create,
        as: "datastore",
        actor: get_actor(socket)
      )
      |> to_form()

    assign(socket, :datastore_form, form)
  end

  defp assign_infrastructure_node_form(socket) do
    form =
      AshPhoenix.Form.for_create(InfrastructureNode, :create,
        as: "infrastructure_node",
        actor: get_actor(socket)
      )
      |> to_form()

    assign(socket, :infrastructure_node_form, form)
  end

  defp assign_constraint_form(socket) do
    form =
      AshPhoenix.Form.for_create(ArchitectureConstraint, :create,
        as: "architecture_constraint",
        actor: get_actor(socket)
      )
      |> to_form()

    assign(socket, :constraint_form, form)
  end

  defp doc_status_tone("documented"), do: :success
  defp doc_status_tone("partial"), do: :warning
  defp doc_status_tone(_), do: :danger

  defp criticality_tone(c) when c in ["mission_critical", "tier_1"], do: :danger
  defp criticality_tone(_), do: :neutral
end
