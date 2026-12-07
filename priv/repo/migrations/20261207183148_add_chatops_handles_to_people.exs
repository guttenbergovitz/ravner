defmodule Ravner.Repo.Migrations.AddChatopsHandlesToPeople do
  use Ecto.Migration

  def change do
    alter table(:people) do
      add :teams_handle, :string
      add :slack_handle, :string
      add :telegram_handle, :string
    end
  end
end
