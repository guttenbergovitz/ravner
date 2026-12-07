defmodule Ravner.ChangesetErrorsTest do
  use ExUnit.Case, async: true

  alias Ravner.ChangesetErrors

  describe "format/2" do
    test "formats Ecto.Changeset errors with placeholder interpolation" do
      cs =
        {%{}, %{email: :string, age: :integer}}
        |> Ecto.Changeset.cast(%{email: "ab"}, [:email, :age])
        |> Ecto.Changeset.validate_required([:age])
        |> Ecto.Changeset.validate_length(:email, min: 5)

      formatted = ChangesetErrors.format(cs)

      assert formatted =~ "age: can't be blank"
      assert formatted =~ "email: should be at least 5 character(s)"
    end

    test "supports custom field and message separators" do
      cs =
        {%{}, %{name: :string}}
        |> Ecto.Changeset.cast(%{}, [:name])
        |> Ecto.Changeset.add_error(:name, "first error")
        |> Ecto.Changeset.add_error(:name, "second error")

      assert ChangesetErrors.format(cs, field_separator: ", ", message_separator: "; ") ==
               "name: second error; first error"
    end

    test "falls back to inspect/1 for non-changeset terms" do
      assert ChangesetErrors.format(:forbidden) == ":forbidden"
    end
  end
end
