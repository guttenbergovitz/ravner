[
  import_deps: [
    :ash,
    :ash_json_api,
    :ash_paper_trail,
    :ash_phoenix,
    :ash_postgres,
    :ecto,
    :ecto_sql,
    :oban,
    :phoenix
  ],
  subdirectories: ["priv/*/migrations"],
  plugins: [Phoenix.LiveView.HTMLFormatter],
  inputs: ["*.{heex,ex,exs}", "{config,lib,test}/**/*.{heex,ex,exs}", "priv/*/seeds.exs"]
]
