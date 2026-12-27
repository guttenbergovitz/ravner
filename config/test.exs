import Config

# Only in tests, remove the complexity from the password hashing algorithm
config :bcrypt_elixir, :log_rounds, 1

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
# Tests must never touch a shared or remote database. The URL comes from
# TEST_DATABASE_URL and defaults to local PostgreSQL. DATABASE_URL and .env
# are deliberately ignored in :test.
test_database_url =
  System.get_env("TEST_DATABASE_URL") ||
    "postgresql://postgres:postgres@localhost:5432/ravner_test"

uri = URI.parse(test_database_url)
local_hosts = [nil, "localhost", "127.0.0.1", "::1"]

if uri.host not in local_hosts and System.get_env("ALLOW_REMOTE_TEST_DB") not in ["1", "true"] do
  raise """
  Refusing to run tests against a non-local database host (#{inspect(uri.host)}).

  Tests must use a local PostgreSQL instance. Set TEST_DATABASE_URL to a
  localhost URL, or set ALLOW_REMOTE_TEST_DB=1 explicitly if you really need
  a remote test database.
  """
end

test_db = "ravner_test#{System.get_env("MIX_TEST_PARTITION")}"
test_uri = %URI{uri | path: "/" <> test_db}
test_database_url = URI.to_string(test_uri)

ssl_opts =
  if String.contains?(test_database_url, "sslmode=require") or
       System.get_env("DB_SSL") == "true" do
    [verify: :verify_none]
  else
    false
  end

config :ravner, Ravner.Repo,
  url: test_database_url,
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2,
  ssl: ssl_opts

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :ravner, RavnerWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "57xOy1W9UaDgzWqu4sGNHLjnLc5+Ty1wEtnFzHTYotD3yI2YHSVqa9i742Whih0E",
  server: false

# In test we don't send emails
config :ravner, Ravner.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Disable expensive runtime checks in tests for high performance
config :phoenix_live_view,
  enable_expensive_runtime_checks: false

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Oban testing configuration
config :ravner, Oban, testing: :inline

# Ash testing configuration
config :ash, :disable_async?, true

# Allow local webhook endpoints in tests
config :ravner, :allow_private_webhooks, true

# MCP testing secret
config :ravner, :mcp_api_key, "test-mcp-secret-token"

# No outbound npm registry lookups in tests; they stub the client explicitly.
config :ravner, :npm_license_registry, false

# Endpoint tests exercise API and /metrics without tokens. Explicit opt-in;
# RavnerWeb.Plugs.AuthFailClosedTest turns it off to check the default.
config :ravner, :allow_unauthenticated_dev, true

config :ravner, :mail_txt_resolver, Ravner.CleanMailDns
config :ravner, :alias_resolver, Ravner.CleanMailDns
