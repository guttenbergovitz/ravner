defmodule Mix.Tasks.Ravner.Crypto.Backfill do
  @shortdoc "Encrypts stored VCS tokens into token_enc (needs RAVNER_ENCRYPTION_KEY)"

  @moduledoc """
  Runs `Ravner.Crypto.Backfill`. Requires `RAVNER_ENCRYPTION_KEY`; without it the task
  reports that nothing was done and changes nothing.

      RAVNER_ENCRYPTION_KEY=... mix ravner.crypto.backfill
  """

  use Boundary, top_level?: true, deps: [Ravner]
  use Mix.Task

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.start")

    case Ravner.Crypto.Backfill.run() do
      {:ok, %{encrypted: n}} ->
        Mix.shell().info("Encrypted #{n} VCS token(s).")

      {:error, :no_key} ->
        Mix.shell().error("No data key: set RAVNER_ENCRYPTION_KEY. Nothing changed.")

      {:error, reason} ->
        Mix.shell().error("Backfill refused (#{inspect(reason)}). Nothing changed.")
    end
  end
end
