defmodule Ravner.Inventory.Discovery do
  @moduledoc """
  Captures what people know about a domain and creates the application they name.

  Exploration goes from the top down: a domain is known, somebody remembers what runs on
  it, and the rest is worked out from there. One call stores the whole answer.
  """

  import Ecto.Query, only: [where: 3]
  require Ash.Query

  alias Ravner.Domains.Domain
  alias Ravner.Governance.AshRunner
  alias Ravner.Inventory
  alias Ravner.Inventory.{Application, DiscoveryNote}
  alias Ravner.Repo

  @loads [:application, :source_person, :recorded_by, :confirmed_by]

  @type error ::
          :empty | :invalid_name | :forbidden | {:application_exists, Application.t()} | term()

  @doc """
  Stores an answer about `domain`. String keys, as sent by the form:

    * `"application_name"` - creates that application on the domain, in the domain's project
    * `"app_type"` - its type, `"unknown"` when not given
    * `"body"` - the statement; may be left out when an application is named
    * `"source"` - who said it: a person's label from the directory or any name
    * `"certainty"` - `"assumed"` (default) or `"confirmed"`

  An application name already in use is an error, not a silent link: two companies can each
  have a "Shop".
  """
  @spec record(Domain.t(), map(), keyword()) :: {:ok, DiscoveryNote.t()} | {:error, error()}
  def record(%Domain{} = domain, params, opts \\ []) do
    name = text(params["application_name"])
    body = text(params["body"])

    if is_nil(name) and is_nil(body) do
      {:error, :empty}
    else
      Repo.transaction(fn ->
        with {:ok, app} <- create_application(name, params, domain, opts),
             {:ok, note} <- create_note(domain, app, body, params, opts) do
          note
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc "Notes of a domain, newest first."
  @spec list_for_domain(integer()) :: [DiscoveryNote.t()]
  def list_for_domain(domain_id) do
    DiscoveryNote |> Ash.Query.filter(domain_id == ^domain_id) |> read()
  end

  @doc "Notes about an application, and notes of its domains that name no application."
  @spec list_for_application(integer(), [integer()]) :: [DiscoveryNote.t()]
  def list_for_application(application_id, domain_ids) do
    DiscoveryNote
    |> Ash.Query.filter(
      application_id == ^application_id or
        (is_nil(application_id) and domain_id in ^domain_ids)
    )
    |> read()
  end

  @spec confirm(DiscoveryNote.t(), keyword()) :: {:ok, DiscoveryNote.t()} | {:error, term()}
  def confirm(%DiscoveryNote{} = note, opts \\ []) do
    actor = Keyword.get(opts, :actor)

    note
    |> Ash.Changeset.for_update(:confirm, %{confirmed_by_id: actor && actor.id}, actor: actor)
    |> Ash.update()
    |> normalize()
  end

  @spec delete(DiscoveryNote.t(), keyword()) :: :ok | {:error, term()}
  def delete(%DiscoveryNote{} = note, opts \\ []) do
    note |> Ash.destroy(actor: Keyword.get(opts, :actor)) |> normalize()
  end

  @doc "How a person is shown and matched in the source field."
  @spec person_label(map()) :: String.t()
  def person_label(person) do
    name = full_name(person)
    if text(person.email), do: "#{name} (#{person.email})", else: name
  end

  defp create_application(nil, _params, _domain, _opts), do: {:ok, nil}

  defp create_application(name, params, domain, opts) do
    slug = slugify(name)

    cond do
      slug == "" ->
        {:error, :invalid_name}

      existing = existing_application(slug) ->
        {:error, {:application_exists, existing}}

      true ->
        attrs = %{
          name: name,
          slug: slug,
          app_type: text(params["app_type"]) || "unknown",
          project_id: domain.project_id
        }

        with {:ok, app} <- Inventory.create_application(attrs, opts),
             {:ok, _link} <- Inventory.link_application_domain(app.id, domain.id, opts) do
          {:ok, app}
        end
    end
  end

  defp existing_application(slug) do
    Application |> where([a], a.slug == ^slug) |> Repo.one()
  end

  defp create_note(domain, app, body, params, opts) do
    actor = Keyword.get(opts, :actor)
    {source_name, person_id} = source(text(params["source"]))
    confirmed? = params["certainty"] == "confirmed"

    attrs = %{
      domain_id: domain.id,
      application_id: app && app.id,
      body: body || "#{app.name} runs here.",
      source_name: source_name,
      source_person_id: person_id,
      certainty: if(confirmed?, do: "confirmed", else: "assumed"),
      recorded_by_id: actor && actor.id,
      confirmed_at: if(confirmed?, do: DateTime.utc_now(:second)),
      confirmed_by_id: if(confirmed?, do: actor && actor.id)
    }

    DiscoveryNote
    |> Ash.Changeset.for_create(:create, attrs, actor: actor)
    |> Ash.create()
    |> normalize()
  end

  # The full label is unambiguous. A bare name links a person only when one person has it.
  defp source(nil), do: {nil, nil}

  defp source(typed) do
    wanted = String.downcase(typed)
    people = Inventory.list_people()

    by_label = Enum.filter(people, &(String.downcase(person_label(&1)) == wanted))
    by_name = Enum.filter(people, &(String.downcase(full_name(&1)) == wanted))

    case {by_label, by_name} do
      {[person], _} -> {full_name(person), person.id}
      {_, [person]} -> {full_name(person), person.id}
      _ -> {typed, nil}
    end
  end

  defp full_name(person), do: String.trim("#{person.first_name} #{person.last_name}")

  defp read(query) do
    query
    |> Ash.Query.sort(inserted_at: :desc, id: :desc)
    |> Ash.Query.load(@loads)
    |> Ash.read!(AshRunner.auth_opts())
  end

  defp normalize({:error, %Ash.Error.Forbidden{}}), do: {:error, :forbidden}
  defp normalize(result), do: result

  # "Sklep główny" -> "sklep-glowny". NFD does not split "ł", so it is replaced by hand.
  defp slugify(name) do
    name
    |> String.downcase()
    |> String.replace("ł", "l")
    |> String.replace("ß", "ss")
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
  end

  defp text(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp text(_), do: nil
end
