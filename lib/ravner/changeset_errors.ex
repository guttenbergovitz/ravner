defmodule Ravner.ChangesetErrors do
  @moduledoc """
  Formats `Ecto.Changeset` validation errors into human-readable strings without
  dynamic atom conversion (`String.to_existing_atom/1`).
  """

  @doc """
  Formats an `Ecto.Changeset` (or fallback error term) into a single display string.

  ## Options

    * `:field_separator` - separator between fields (default: `"; "`)
    * `:message_separator` - separator between multiple errors on the same field (default: `", "`)
  """
  @spec format(Ecto.Changeset.t() | term(), keyword()) :: String.t()
  def format(error, opts \\ [])

  def format(%Ecto.Changeset{} = changeset, opts) do
    field_sep = Keyword.get(opts, :field_separator, "; ")
    msg_sep = Keyword.get(opts, :message_separator, ", ")

    Ecto.Changeset.traverse_errors(changeset, fn {msg, msg_opts} ->
      Enum.reduce(msg_opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
    |> Enum.map_join(field_sep, fn {field, msgs} ->
      "#{field}: #{Enum.join(msgs, msg_sep)}"
    end)
  end

  def format(err, _opts), do: inspect(err)
end
