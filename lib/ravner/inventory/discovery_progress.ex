defmodule Ravner.Inventory.DiscoveryProgress do
  @moduledoc """
  How far each domain is on the way from "somebody remembers it" to a known owner and code,
  the one question to ask next, and whom to ask.

  Ownership is more than a person: a company or brand owns the application, and a person or
  an outside contractor looks after it. Each is its own step.

  Redirects, placeholders and archived domains run nothing of their own and are left out.
  """

  import Ecto.Query

  alias Ravner.Domains.{Domain, Query}
  alias Ravner.Governance.AshRunner
  alias Ravner.Inventory
  alias Ravner.Inventory.{Application, Discovery}
  alias Ravner.Repo

  @explored_states [:priority, :active, :under_review]

  @steps [
    unknown: "Nothing known",
    lead: "Somebody knows something",
    assumed: "Application assumed",
    company: "Owning company missing",
    caretaker: "Caretaker missing",
    code: "Code not located",
    done: "Known"
  ]

  @type step :: :unknown | :lead | :assumed | :company | :caretaker | :code | :done
  @type contact :: %{kind: :person | :company | :name | :nobody, id: term(), label: String.t()}
  @type row :: %{
          domain: Domain.t(),
          application: Application.t() | nil,
          step: step(),
          question: String.t() | nil,
          ask: contact() | nil
        }

  @doc "Steps in order, with their labels."
  @spec steps() :: [{step(), String.t()}]
  def steps, do: @steps

  @doc "One row per explored domain. Options: `:scope`, `:domain_id`."
  @spec rows(keyword()) :: [row()]
  def rows(opts \\ []) do
    domains = domains(opts)
    ids = Enum.map(domains, & &1.id)
    notes = ids |> Discovery.list_for_domains() |> Enum.group_by(& &1.domain_id)
    apps = applications(domains, ids)

    Enum.map(domains, &row(&1, Map.get(apps, &1.id, []), Map.get(notes, &1.id, [])))
  end

  @doc "Open rows grouped by whom to ask, the longest list first and unknown contacts last."
  @spec by_contact([row()]) :: [{contact(), [row()]}]
  def by_contact(rows) do
    rows
    |> Enum.reject(&(&1.step == :done))
    |> Enum.group_by(& &1.ask)
    |> Enum.sort_by(fn {ask, rows} -> {ask.kind == :nobody, -length(rows), ask.label} end)
  end

  @spec counts([row()]) :: %{step() => non_neg_integer()}
  def counts(rows) do
    found = Enum.frequencies_by(rows, & &1.step)
    Map.new(@steps, fn {step, _label} -> {step, Map.get(found, step, 0)} end)
  end

  defp domains(opts) do
    Domain
    |> where([d], d.lifecycle_state in @explored_states)
    |> Query.filter_by_scope(Keyword.get(opts, :scope))
    |> then(fn q ->
      case opts[:domain_id] do
        nil -> q
        id -> where(q, [d], d.id == ^id)
      end
    end)
    |> order_by([d], asc: d.name)
    |> Repo.all()
    |> Ash.load!(
      [
        organization: [:manager],
        brand: [:brand_manager],
        project: [:project_manager, :product_owner, organization: [:manager]]
      ],
      AshRunner.auth_opts()
    )
  end

  # Applications are linked through a join table; older domains only have `application_id`.
  defp applications(domains, ids) do
    linked = Inventory.list_applications(domain_ids: ids)
    known = MapSet.new(linked, & &1.id)

    legacy_ids =
      for d <- domains, d.application_id, d.application_id not in known, uniq: true do
        d.application_id
      end

    all =
      if legacy_ids == [],
        do: linked,
        else: linked ++ Enum.filter(Inventory.list_applications(), &(&1.id in legacy_ids))

    by_id = Map.new(all, &{&1.id, &1})

    joined =
      for app <- linked, domain <- app.domains, reduce: %{} do
        acc -> Map.update(acc, domain.id, [app], &[app | &1])
      end

    for d <- domains, app = by_id[d.application_id], reduce: joined do
      acc -> Map.update(acc, d.id, [app], &Enum.uniq_by([app | &1], fn a -> a.id end))
    end
  end

  defp row(domain, [], []),
    do: build(domain, nil, :unknown, "What runs here, and who would know?", contact(domain))

  defp row(domain, [], [note | _]),
    do: build(domain, nil, :lead, "Which application is it?", source(note) || contact(domain))

  # With several applications the least known one decides.
  defp row(domain, apps, notes) do
    order = Keyword.keys(@steps)

    apps
    |> Enum.sort_by(& &1.name)
    |> Enum.map(&application_row(domain, &1, notes))
    |> Enum.min_by(fn row -> Enum.find_index(order, &(&1 == row.step)) end)
  end

  defp application_row(domain, app, notes) do
    about = Enum.filter(notes, &(&1.application_id == app.id))
    told_by = Enum.find_value(about ++ notes, &source/1) || contact(domain)

    cond do
      about != [] and Enum.any?(about, &(&1.certainty == "denied")) and
          not Enum.any?(about, &(&1.certainty == "confirmed")) ->
        question = "It is not #{app.name}. What runs here then?"
        build(domain, app, :assumed, question, told_by)

      # An application linked by hand has no note at all; only a stated doubt needs an answer.
      about != [] and Enum.all?(about, &(&1.certainty == "assumed")) ->
        build(domain, app, :assumed, "Is it really #{app.name}?", told_by)

      is_nil(owner(domain)) ->
        build(domain, app, :company, "Which company or brand owns #{app.name}?", told_by)

      is_nil(app.technical_owner_id) and is_nil(app.maintainer_organization_id) ->
        question = "Who looks after #{app.name}: a person or a contractor?"
        build(domain, app, :caretaker, question, told_by)

      app.repositories == [] and not code_elsewhere?(app) ->
        build(domain, app, :code, "Where is the code of #{app.name}?", caretaker(app))

      true ->
        build(domain, app, :done, nil, nil)
    end
  end

  # Code held outside needs no repository here, once it is known which company has it.
  defp code_elsewhere?(app) do
    app.code_custody in ["agency", "vendor"] and app.maintainer_organization_id != nil
  end

  defp build(domain, app, step, question, ask) do
    %{domain: domain, application: app, step: step, question: question, ask: ask}
  end

  defp owner(domain), do: company(domain) || loaded(domain.brand)

  defp company(domain) do
    loaded(domain.organization) || (loaded(domain.project) && loaded(domain.project.organization))
  end

  defp caretaker(app) do
    case loaded(app.maintainer_organization) do
      nil -> person(app.technical_owner)
      company -> company_contact(company)
    end
  end

  defp source(%{source_person: %{id: _} = person}), do: person(person)
  defp source(%{source_name: nil}), do: nil

  defp source(%{source_name: name}),
    do: %{kind: :name, id: String.downcase(name), label: name}

  # Without a source: the people responsible for the domain, then its company or brand.
  defp contact(domain) do
    project = loaded(domain.project)
    company = company(domain)
    brand = loaded(domain.brand)

    (project && (person(project.project_manager) || person(project.product_owner))) ||
      (company && (person(company.manager) || company_contact(company))) ||
      (brand && person(brand.brand_manager)) ||
      %{kind: :nobody, id: nil, label: "Nobody to ask yet"}
  end

  defp person(%{id: id} = person) do
    name = String.trim("#{person.first_name} #{person.last_name}")
    %{kind: :person, id: id, label: if(name == "", do: person.email, else: name)}
  end

  defp person(_), do: nil

  defp company_contact(company),
    do: %{kind: :company, id: company.id, label: company.display_name || company.name}

  defp loaded(%{id: _} = record), do: record
  defp loaded(_), do: nil
end
