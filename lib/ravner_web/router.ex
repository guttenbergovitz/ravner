defmodule RavnerWeb.Router do
  use RavnerWeb, :router

  import RavnerWeb.UserAuth

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:fetch_live_flash)
    plug(:put_root_layout, html: {RavnerWeb.Layouts, :root})
    plug(:protect_from_forgery)

    plug(:put_secure_browser_headers, %{
      "content-security-policy" =>
        "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; font-src 'self' data:; connect-src 'self' ws: wss:; object-src 'none'; base-uri 'self'; frame-ancestors 'self';"
    })

    plug(RavnerWeb.Plugs.RequireSetup)
    plug(:fetch_current_scope_for_user)
  end

  pipeline :api do
    plug(:accepts, ["json"])
  end

  pipeline :require_admin do
    plug(RavnerWeb.Plugs.RequireRole, :admin)
  end

  pipeline :require_editor do
    plug(RavnerWeb.Plugs.RequireRole, :editor)
  end

  pipeline :metrics do
    plug :accepts, ["text", "plain"]
    plug RavnerWeb.Plugs.RequireMetricsAuth
  end

  pipeline :mcp_api do
    plug :accepts, ["json"]
    plug RavnerWeb.Plugs.RequireMcpAuth
  end

  # Bearer-token REST API pipeline; :fetch_session is only used by GET /api/v1/open_api for Swagger UI.
  # sobelow_skip ["Config.CSRF"]
  pipeline :json_api do
    plug :accepts, ["json", "json-api"]
    plug :fetch_session
    plug :fetch_current_scope_for_user
    plug RavnerWeb.Plugs.RequireApiAuth
  end

  pipeline :admin_api_docs do
    plug :accepts, ["html", "json", "json-api"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :protect_from_forgery

    plug :put_secure_browser_headers, %{
      "content-security-policy" =>
        "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; connect-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'self';"
    }

    plug RavnerWeb.Plugs.RequireSetup
    plug :fetch_current_scope_for_user
  end

  scope "/", RavnerWeb do
    get("/health", HealthController, :index)
  end

  scope "/", RavnerWeb do
    pipe_through :metrics
    get("/metrics", MetricsController, :index)
  end

  scope "/mcp" do
    pipe_through :mcp_api
    forward "/", AshAi.Mcp.Router, otp_app: :ravner
  end

  scope "/api" do
    pipe_through [:admin_api_docs, :require_authenticated_user, :require_admin]

    forward "/swagger-ui", OpenApiSpex.Plug.SwaggerUI,
      path: "/api/v1/open_api",
      title: "Ravner Governance & Inventory REST API"
  end

  scope "/api" do
    scope "/v1" do
      pipe_through :json_api
      forward "/", RavnerWeb.AshJsonApiRouter
    end
  end

  scope "/", RavnerWeb do
    pipe_through(:browser)

    get("/setup", SetupController, :new)
    post("/setup", SetupController, :create)
  end

  # Other scopes may use custom stacks.
  # scope "/api", RavnerWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:ravner, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through(:browser)

      live_dashboard("/dashboard", metrics: RavnerWeb.Telemetry)
      forward("/mailbox", Plug.Swoosh.MailboxPreview)
    end
  end

  ## Authentication routes

  scope "/", RavnerWeb do
    pipe_through([:browser, :require_authenticated_user])

    get("/users/settings", UserSettingsController, :edit)
    put("/users/settings", UserSettingsController, :update)
    get("/users/settings/confirm-email/:token", UserSettingsController, :confirm_email)
  end

  scope "/", RavnerWeb do
    pipe_through(:browser)

    live_session :public, on_mount: [{RavnerWeb.UserAuth, :mount_current_scope}] do
      live("/", LandingLive.Index, :index)
    end
  end

  # Editor ownership workbench routes — declared before /ownership/applications/:id
  # so /ownership/applications/new matches here and enforces :require_editor.
  scope "/ownership", RavnerWeb do
    pipe_through([:browser, :require_authenticated_user, :require_editor])

    live_session :ownership_editor, on_mount: [{RavnerWeb.UserAuth, :ensure_editor}] do
      live("/applications/new", OwnershipLive.ApplicationForm, :new)
      live("/applications/:id/edit", OwnershipLive.ApplicationForm, :edit)
    end
  end

  scope "/", RavnerWeb do
    pipe_through([:browser, :require_authenticated_user])

    get("/domains/export", DomainExportController, :index)

    get(
      "/projects/:project_id/export/archimate",
      ArchitectureExportController,
      :export_project_archimate
    )

    post("/admin/unmasquerade", MasqueradeController, :delete)
    delete("/admin/unmasquerade", MasqueradeController, :delete)

    live_session :authenticated, on_mount: [{RavnerWeb.UserAuth, :ensure_authenticated}] do
      live("/dashboard", DashboardLive.Index, :index)
      live("/domains", DomainLive.Index, :index)
      live("/domains/new", DomainLive.Index, :new)
      live("/domains/import", DomainLive.Index, :import)
      live("/domains/:id", DomainLive.Show, :show)
      live("/domains/:id/a11y", DomainLive.A11yReport, :index)
      live("/domains/:id/lighthouse", DomainLive.LighthouseReport, :index)
      live("/domains/:id/security", DomainLive.SecurityReport, :index)

      # Ownership hierarchy views (read-only, all authenticated users)
      live("/ownership", OwnershipLive.Index, :index)
      live("/ownership/discovery", OwnershipLive.Discovery, :index)
      live("/ownership/delivery", OwnershipLive.Delivery, :index)
      live("/ownership/landscape", OwnershipLive.Landscape, :index)
      live("/ownership/applications/:id", OwnershipLive.ApplicationShow, :show)
      live("/ownership/brands/:id", OwnershipLive.BrandShow, :show)
      live("/ownership/organizations/:id", OwnershipLive.OrganizationShow, :show)
      live("/ownership/projects/:id", OwnershipLive.ProjectShow, :show)
      live("/ownership/people/:id", OwnershipLive.PersonShow, :show)

      # Uptime monitoring (accessible to all authenticated users)
      live("/uptime", UptimeLive.Index, :index)
      live("/uptime/:domain_id", UptimeLive.Show, :show)
    end
  end

  # Editor governance routes — admins and editors manage inventory ownership.
  scope "/admin", RavnerWeb do
    pipe_through([:browser, :require_authenticated_user, :require_editor])

    live_session :admin_governance, on_mount: [{RavnerWeb.UserAuth, :ensure_editor}] do
      live("/organizations/new", AdminLive.OrganizationLive.Index, :new)
      live("/organizations/:id/edit", AdminLive.OrganizationLive.Index, :edit)
      live("/people", AdminLive.PersonLive.Index, :index)
      live("/people/new", AdminLive.PersonLive.Index, :new)
      live("/people/:id/edit", AdminLive.PersonLive.Index, :edit)
      live("/projects/new", AdminLive.ProjectLive.Index, :new)
      live("/projects/:id/edit", AdminLive.ProjectLive.Index, :edit)
      live("/repositories", AdminLive.Repositories, :index)
      live("/triage", AdminLive.AssetTriage, :index)
      live("/renewals", AdminLive.Renewals, :index)
      live("/risk-exceptions", AdminLive.RiskExceptions, :index)
      live("/compliance", AdminLive.Compliance, :index)
      live("/reports/executive", AdminLive.ExecutiveReport, :index)
    end

    get("/repositories/:id/sbom.cdx.json", SbomController, :download_repository)
    get("/projects/:id/sbom.cdx.json", SbomController, :download_project)
  end

  # Admin-only routes — require :admin role via plug and on_mount.
  scope "/admin", RavnerWeb do
    pipe_through([:browser, :require_authenticated_user, :require_admin])

    live_session :admin, on_mount: [{RavnerWeb.UserAuth, :ensure_admin}] do
      live("/telemetry", AdminLive.TelemetryLive, :index)
      live("/users", AdminLive.Users, :index)
      live("/users/new", AdminLive.Users, :new)
      live("/users/:id/edit", AdminLive.Users, :edit)
      live("/api-tokens", AdminLive.ApiTokens, :index)
      live("/invites", AdminLive.Invites, :index)
      live("/invites/new", AdminLive.Invites, :new)
      live("/settings", AdminLive.Settings, :index)
      live("/settings/connections", AdminLive.Connections, :index)
      live("/settings/connections/:id", AdminLive.ConnectionWizard, :edit)
      live("/settings/sso", AdminLive.SsoSettings, :index)
      live("/settings/ticketing", AdminLive.TicketingSettings, :index)
      live("/settings/delivery", AdminLive.DeliverySettings, :index)
      live("/settings/notifications", AdminLive.NotificationRules, :index)
      live("/settings/system", AdminLive.SystemStatus, :index)
      live("/settings/backup", AdminLive.Backup, :index)
      live("/breach-findings", AdminLive.BreachFindingsLive, :index)
      live("/certificates", AdminLive.Certificates, :index)
      live("/domain-registrations", AdminLive.DomainRegistrations, :index)
      live("/brands/new", AdminLive.BrandLive.Index, :new)
      live("/brands/:id/edit", AdminLive.BrandLive.Index, :edit)
      live("/jobs", AdminLive.Jobs, :index)
      live("/uptime/notifications", AdminLive.UptimeNotifications, :index)
      live("/design-system", AdminLive.DesignSystem, :index)
    end

    get("/settings/backup/download", BackupController, :download)
    post("/masquerade/:user_id", MasqueradeController, :create)
    post("/masquerade", MasqueradeController, :create)
  end

  # Invite accept route — accessible without full auth (user sets password here)
  scope "/", RavnerWeb do
    pipe_through([:browser])

    # One-time answer to a discovery question, for people without an account
    get("/answer/:token", DiscoveryAnswerController, :show)
    post("/answer/:token", DiscoveryAnswerController, :create)

    get("/users/invite/:token", UserInviteController, :show)
    post("/users/invite/:token", UserInviteController, :create)
  end

  scope "/", RavnerWeb do
    pipe_through([:browser])

    get("/users/log-in", UserSessionController, :new)
    get("/auth/oidc/login", OidcAuthController, :login)
    get("/auth/oidc/callback", OidcAuthController, :callback)
    get("/users/log-in/one-time/:token", UserSessionController, :one_time_login)
    post("/users/log-in/one-time/:token", UserSessionController, :one_time_login_confirm)
    get("/users/log-in/:token", UserSessionController, :confirm)
    post("/users/log-in", UserSessionController, :create)
    delete("/users/log-out", UserSessionController, :delete)

    get("/users/reset-password/:token", UserResetPasswordController, :new)
    post("/users/reset-password", UserResetPasswordController, :create)
  end
end
