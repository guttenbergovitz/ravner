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
  alias Ravner.Inventory.{Application, DiscoveryClues, DiscoveryNote, Person}
  alias Ravner.Repo

  @loads [:application, :source_person, :recorded_by, :confirmed_by]

  @type error ::
          :empty
          | :invalid_name
          | :invalid_maintainer
          | :maintainer_without_application
          | :no_clue
          | :forbidden
          | {:application_exists, Application.t()}
          | term()

  @doc """
  Stores an answer about `domain`. String keys, as sent by the form:

    * `"application_name"` - an application already on this domain, or a new one created on
      it in the domain's project
    * `"app_type"` - its type, `"unknown"` when not given
    * `"maintainer"` - the company that looks after the application; a name that is not in the
      directory is added as a contractor
    * `"body"` - the statement; may be left out when an application is named
    * `"source"` - who said it: a person's label from the directory or any name
    * `"certainty"` - `"assumed"` (default) or `"confirmed"`

  An application name in use on another domain is an error, not a silent link: two companies
  can each have a "Shop".
  """
  @spec record(Domain.t(), map(), keyword()) :: {:ok, DiscoveryNote.t()} | {:error, error()}
  def record(%Domain{} = domain, params, opts \\ []) do
    name = text(params["application_name"])
    body = text(params["body"])

    maintainer = text(params["maintainer"])

    cond do
      is_nil(name) and maintainer != nil -> {:error, :maintainer_without_application}
      is_nil(name) and is_nil(body) -> {:error, :empty}
      true -> store(domain, name, body, maintainer, params, opts)
    end
  end

  @doc "Notes of a domain, newest first."
  @spec list_for_domain(integer()) :: [DiscoveryNote.t()]
  def list_for_domain(domain_id) do
    DiscoveryNote |> Ash.Query.filter(domain_id == ^domain_id) |> read()
  end

  @doc "Notes of several domains, newest first."
  @spec list_for_domains([integer()]) :: [DiscoveryNote.t()]
  def list_for_domains(domain_ids) do
    DiscoveryNote |> Ash.Query.filter(domain_id in ^domain_ids) |> read()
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

  @doc "Assumptions that come from this user and still wait for their answer."
  @spec list_waiting_for(map()) :: [DiscoveryNote.t()]
  def list_waiting_for(%{id: user_id}) do
    case Repo.get_by(Person, user_id: user_id) do
      nil ->
        []

      person ->
        DiscoveryNote
        |> Ash.Query.filter(source_person_id == ^person.id and certainty == "assumed")
        |> Ash.Query.load(:domain)
        |> read()
    end
  end

  @doc """
  Links an application of a related domain (`DiscoveryClues`) as an assumption. Only an
  application that the clues point to is accepted.
  """
  @spec accept_clue(Domain.t(), integer(), keyword()) ::
          {:ok, DiscoveryNote.t()} | {:error, error()}
  def accept_clue(%Domain{} = domain, application_id, opts \\ []) do
    related = DiscoveryClues.related() |> Map.get(domain.id, [])
    app = Inventory.get_application!(application_id)
    ids = MapSet.new(app.domains, & &1.id)

    case Enum.find(related, &(&1.domain_id in ids)) do
      nil ->
        {:error, :no_clue}

      match ->
        body = "Probably #{app.name}, like #{match.name}: #{Enum.join(match.reasons, ", ")}."

        Repo.transaction(fn ->
          with {:ok, _} <- Inventory.link_application_domain(app.id, domain.id, opts),
               {:ok, note} <- create_note(domain, app, body, nil, %{}, opts) do
            note
          else
            {:error, reason} -> Repo.rollback(reason)
          end
        end)
    end
  end

  @spec confirm(DiscoveryNote.t(), keyword()) :: {:ok, DiscoveryNote.t()} | {:error, term()}
  def confirm(%DiscoveryNote{} = note, opts \\ []), do: answer(note, :confirm, opts)

  @doc "The statement turned out wrong. The application stays linked until somebody corrects it."
  @spec deny(DiscoveryNote.t(), keyword()) :: {:ok, DiscoveryNote.t()} | {:error, term()}
  def deny(%DiscoveryNote{} = note, opts \\ []), do: answer(note, :deny, opts)

  defp answer(note, action, opts) do
    actor = Keyword.get(opts, :actor)

    note
    |> Ash.Changeset.for_update(action, %{confirmed_by_id: actor && actor.id}, actor: actor)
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

  defp store(domain, name, body, maintainer, params, opts) do
    Repo.transaction(fn ->
      with {:ok, company} <- company(maintainer, opts),
           {:ok, app} <- application(name, known(params, company), domain, opts),
           {:ok, note} <- create_note(domain, app, body, company, params, opts) do
        note
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # Only what was given, so a later answer never erases an earlier one.
  defp known(params, company) do
    type = text(params["app_type"])

    %{}
    |> then(&if type in [nil, "unknown"], do: &1, else: Map.put(&1, :app_type, type))
    |> then(&if company, do: Map.put(&1, :maintainer_organization_id, company.id), else: &1)
  end

  defp company(nil, _opts), do: {:ok, nil}

  defp company(name, opts) do
    wanted = String.downcase(name)
    slug = slugify(name)

    existing =
      Enum.find(Inventory.list_organizations(), fn org ->
        wanted in [String.downcase(org.name), String.downcase(org.display_name || "")] or
          slug == org.slug
      end)

    cond do
      existing -> {:ok, existing}
      slug == "" -> {:error, :invalid_maintainer}
      true -> Inventory.create_organization(%{name: name, slug: slug, type: :contractor}, opts)
    end
  end

  defp application(nil, _known, _domain, _opts), do: {:ok, nil}

  defp application(name, known, domain, opts) do
    slug = slugify(name)

    cond do
      slug == "" ->
        {:error, :invalid_name}

      existing = existing_application(slug) ->
        if on_domain?(existing, domain),
          do: update_application(existing, known, opts),
          else: {:error, {:application_exists, existing}}

      true ->
        attrs = Map.merge(%{name: name, slug: slug, project_id: domain.project_id}, known)

        with {:ok, app} <- Inventory.create_application(attrs, opts),
             {:ok, _link} <- Inventory.link_application_domain(app.id, domain.id, opts) do
          {:ok, app}
        end
    end
  end

  defp existing_application(slug) do
    Application |> where([a], a.slug == ^slug) |> Repo.one()
  end

  defp on_domain?(app, domain) do
    domain.application_id == app.id or
      Enum.any?(Inventory.list_domain_applications(domain.id), &(&1.application_id == app.id))
  end

  defp update_application(app, known, _opts) when known == %{}, do: {:ok, app}
  defp update_application(app, known, opts), do: Inventory.update_application(app, known, opts)

  defp create_note(domain, app, body, company, params, opts) do
    actor = Keyword.get(opts, :actor)
    {source_name, person_id} = source(text(params["source"]))
    confirmed? = params["certainty"] == "confirmed"

    attrs = %{
      domain_id: domain.id,
      application_id: app && app.id,
      body: body || default_body(app, company),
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

  defp default_body(app, nil), do: "#{app.name} runs here."

  defp default_body(app, company),
    do: "#{app.name} runs here. #{company.display_name || company.name} maintains it."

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
