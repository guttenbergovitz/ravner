defmodule Ravner.Notifications.RuleValidateChannels do
  @moduledoc """
  Ash validation ensuring every entry in `channels` belongs to the supported
  delivery channel set (`email`, `slack`, `teams`, `discord`, `telegram`, `sms`).
  """
  use Ash.Resource.Validation

  @allowed_channels ["email", "slack", "teams", "discord", "telegram", "sms"]

  @impl Ash.Resource.Validation
  def validate(changeset, _opts, _context) do
    case Ash.Changeset.get_attribute(changeset, :channels) do
      nil ->
        :ok

      channels when is_list(channels) ->
        invalid = Enum.reject(channels, &(&1 in @allowed_channels))

        if invalid == [] do
          :ok
        else
          {:error,
           field: :channels, message: "contains unsupported channels: #{Enum.join(invalid, ", ")}"}
        end

      _ ->
        {:error, field: :channels, message: "must be a list of channel identifiers"}
    end
  end
end
