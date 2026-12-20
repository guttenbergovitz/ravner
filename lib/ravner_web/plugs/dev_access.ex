defmodule RavnerWeb.Plugs.DevAccess do
  @moduledoc """
  Single source for the local-development bypass of token checks.

  The bypass is opt-in (`config :ravner, :allow_unauthenticated_dev`, set in
  `config/dev.exs` only) and is never honored in `:prod`, whatever the flag says.
  """

  require Logger

  @spec bypass_enabled?() :: boolean()
  def bypass_enabled? do
    env = Application.get_env(:ravner, :environment)

    env != :prod and Application.get_env(:ravner, :allow_unauthenticated_dev, false) == true
  end

  @spec warn_bypass(String.t()) :: :ok
  def warn_bypass(surface) do
    Logger.warning("#{surface}: unauthenticated access allowed by dev bypass")
  end
end
