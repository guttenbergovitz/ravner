defmodule RavnerWeb.NavContext do
  @moduledoc """
  Thematic sections for the contextual sidebar.

  Each section groups the links that belong together (inventory, ownership,
  operations, governance, ...). A page's sidebar shows only its section, so a
  reader sees the neighbouring tools for the task at hand instead of the whole
  product. The active link is the one with the longest matching path prefix
  across all sections, so overlapping prefixes resolve to one item.
  """

  @sections [
    %{
      key: :inventory,
      title: "Inventory",
      links: [
        %{label: "Domains", path: "/domains", icon: "hero-globe-alt"},
        %{label: "Repositories", path: "/admin/repositories", icon: "hero-code-bracket"},
        %{label: "Asset triage", path: "/admin/triage", icon: "hero-funnel"}
      ]
    },
    %{
      key: :ownership,
      title: "Ownership",
      links: [
        %{label: "Overview", path: "/ownership", icon: "hero-squares-2x2"},
        %{label: "Discovery", path: "/ownership/discovery", icon: "hero-map"},
        %{
          label: "Landscape",
          path: "/ownership/landscape",
          icon: "hero-cube-transparent",
          match: ["/ownership/landscape", "/ownership/applications"]
        },
        %{label: "Delivery", path: "/ownership/delivery", icon: "hero-truck"},
        %{label: "People directory", path: "/admin/people", icon: "hero-identification"}
      ]
    },
    %{
      key: :operations,
      title: "Operations",
      links: [
        %{label: "Uptime", path: "/uptime", icon: "hero-signal"},
        %{label: "SSL certificates", path: "/admin/certificates", icon: "hero-lock-closed"},
        %{
          label: "Domain registrations",
          path: "/admin/domain-registrations",
          icon: "hero-globe-alt",
          admin_only: true
        },
        %{label: "Renewal calendar", path: "/admin/renewals", icon: "hero-calendar-days"},
        %{
          label: "Breach findings",
          path: "/admin/breach-findings",
          icon: "hero-shield-exclamation",
          admin_only: true
        }
      ]
    },
    %{
      key: :governance,
      title: "Governance",
      links: [
        %{
          label: "Technical evidence",
          path: "/admin/compliance",
          icon: "hero-clipboard-document-check"
        },
        %{label: "Risk exceptions", path: "/admin/risk-exceptions", icon: "hero-document-check"},
        %{
          label: "Executive report",
          path: "/admin/reports/executive",
          icon: "hero-document-chart-bar"
        }
      ]
    },
    %{
      key: :access,
      title: "People & access",
      links: [
        %{label: "Users & logins", path: "/admin/users", icon: "hero-users", admin_only: true},
        %{label: "People directory", path: "/admin/people", icon: "hero-identification"},
        %{label: "Invites", path: "/admin/invites", icon: "hero-envelope-open", admin_only: true},
        %{label: "API tokens", path: "/admin/api-tokens", icon: "hero-key", admin_only: true}
      ]
    },
    %{
      key: :notifications,
      title: "Notifications & delivery",
      links: [
        %{
          label: "Delivery channels",
          path: "/admin/settings/delivery",
          icon: "hero-paper-airplane"
        },
        %{
          label: "Routing rules & logs",
          path: "/admin/settings/notifications",
          icon: "hero-bell-alert"
        },
        %{
          label: "Legacy uptime policies",
          path: "/admin/uptime/notifications",
          icon: "hero-clock",
          admin_only: true
        }
      ]
    },
    %{
      key: :integrations,
      title: "Integrations & keys",
      links: [
        %{
          label: "Connections",
          path: "/admin/settings/connections",
          icon: "hero-link",
          admin_only: true
        },
        %{label: "Scanners & VCS keys", path: "/admin/settings", icon: "hero-wrench-screwdriver"},
        %{
          label: "Single sign-on (OIDC)",
          path: "/admin/settings/sso",
          icon: "hero-finger-print",
          admin_only: true
        },
        %{
          label: "Issue trackers",
          path: "/admin/settings/ticketing",
          icon: "hero-ticket",
          admin_only: true
        }
      ]
    },
    %{
      key: :platform,
      title: "Platform",
      links: [
        %{
          label: "Telemetry & OTel",
          path: "/admin/telemetry",
          icon: "hero-chart-bar-square",
          admin_only: true
        },
        %{
          label: "Background jobs",
          path: "/admin/jobs",
          icon: "hero-queue-list",
          admin_only: true
        },
        %{
          label: "System status",
          path: "/admin/settings/system",
          icon: "hero-cpu-chip",
          admin_only: true
        },
        %{
          label: "Backup & restore",
          path: "/admin/settings/backup",
          icon: "hero-archive-box",
          admin_only: true
        },
        %{
          label: "Design system",
          path: "/admin/design-system",
          icon: "hero-swatch",
          admin_only: true
        }
      ]
    }
  ]

  @default_section :platform

  @doc "All thematic sections in display order."
  def sections, do: @sections

  @doc "Section by key."
  def section(key), do: Enum.find(@sections, &(&1.key == key))

  @doc "Links of a section visible to the viewer (admin-only links hidden for non-admins)."
  def visible_links(section_key, admin?) do
    section(section_key).links
    |> Enum.filter(&(admin? || !Map.get(&1, :admin_only, false)))
  end

  @doc """
  Resolves the section and active link for a request path.

  Returns `{section_key, active_path}`. `active_path` is nil when no link matches;
  the section then falls back to Platform.
  """
  def resolve(path) do
    path = path || ""

    candidates =
      for section <- @sections,
          link <- section.links,
          pattern <- Map.get(link, :match, [link.path]),
          prefix_match?(path, pattern) do
        {section.key, link.path, String.length(pattern)}
      end

    case Enum.max_by(candidates, &elem(&1, 2), fn -> nil end) do
      {key, link_path, _len} -> {key, link_path}
      nil -> {@default_section, nil}
    end
  end

  defp prefix_match?(path, link_path) do
    path == link_path or String.starts_with?(path, link_path <> "/")
  end
end
