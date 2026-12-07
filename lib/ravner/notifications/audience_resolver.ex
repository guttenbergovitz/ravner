defmodule Ravner.Notifications.AudienceResolver do
  @moduledoc """
  Dynamically resolves notification audiences from Ravner's ownership graph
  and encrypted channel settings for a given `Ravner.Notifications.Rule`.

  Ownership mapping:
  - **Functional owners**: Domain/Project Project Manager (PM) and Product Owner (PO).
  - **Business owners**: Organization Manager and Brand Manager.
  - **Security admins**: Active users with `role: :admin`.
  - **ChatOps channels**: Enabled & configured global Slack, Teams, Discord, and Telegram channels.
  """

  import Ecto.Query

  alias Ravner.Accounts.User
  alias Ravner.DeliverySettings
  alias Ravner.Domains
  alias Ravner.Domains.Domain
  alias Ravner.Governance.AshRunner
  alias Ravner.Inventory.{Application, Project, ProjectRepository}
  alias Ravner.Notifications.Rule
  alias Ravner.Repo

  @chatops_channel_map %{
    "slack" => :slack,
    "teams" => :teams,
    "discord" => :discord,
    "telegram" => :telegram
  }

  @type resolved_audience :: %{
          functional_emails: [String.t()],
          business_emails: [String.t()],
          security_admin_emails: [String.t()],
          email_recipients: [String.t()],
          chatops_channels: [:slack | :teams | :discord | :telegram],
          sms_numbers: [String.t()],
          teams_handles: [String.t()],
          slack_handles: [String.t()],
          telegram_handles: [String.t()],
          owner_labels: [String.t()],
          business_escalation_pending?: boolean()
        }

  @doc """
  Resolves the effective recipients and delivery channels for an event context and rule.

  Options:
  - `:stage` — `:initial` (default) or `:escalation`. When `rule.business_escalation_minutes > 0`,
    business owners are held back at `:initial` (`business_escalation_pending?: true`) and
    included at `:escalation`.
  """
  @spec resolve(map(), Rule.t(), keyword()) :: resolved_audience()
  def resolve(context, %Rule{} = rule, opts \\ []) when is_map(context) do
    stage = Keyword.get(opts, :stage, :initial)
    ownership = resolve_ownership(context)

    functional_emails = ownership.functional_emails
    business_emails = ownership.business_emails

    security_admin_emails =
      if rule.notify_security_admins, do: list_security_admin_emails(), else: []

    include_business_now? = include_business_now?(rule, stage)

    business_escalation_pending? =
      stage == :initial and rule.enabled and rule.notify_business_owners and
        rule.business_escalation_minutes > 0 and business_emails != []

    email_recipients =
      if rule.enabled and "email" in rule.channels do
        collect_emails(
          rule,
          functional_emails,
          business_emails,
          security_admin_emails,
          include_business_now?
        )
      else
        []
      end

    chatops_channels =
      if rule.enabled and stage == :initial do
        resolve_enabled_chatops_channels(rule.channels)
      else
        []
      end

    sms_numbers =
      if rule.enabled and "sms" in rule.channels do
        collect_sms_numbers(rule, ownership, include_business_now?)
      else
        []
      end

    %{
      functional_emails: functional_emails,
      business_emails: business_emails,
      security_admin_emails: security_admin_emails,
      email_recipients: email_recipients,
      chatops_channels: chatops_channels,
      sms_numbers: sms_numbers,
      teams_handles: ownership.teams_handles,
      slack_handles: ownership.slack_handles,
      telegram_handles: ownership.telegram_handles,
      owner_labels: ownership.owner_labels,
      business_escalation_pending?: business_escalation_pending?
    }
  end

  defp include_business_now?(%Rule{notify_business_owners: false}, _stage), do: false
  defp include_business_now?(%Rule{business_escalation_minutes: 0}, _stage), do: true
  defp include_business_now?(_rule, :escalation), do: true
  defp include_business_now?(_rule, _stage), do: false

  defp collect_emails(rule, functional, business, admins, include_business?) do
    []
    |> maybe_concat(rule.notify_functional_owners, functional)
    |> maybe_concat(include_business?, business)
    |> maybe_concat(rule.notify_security_admins, admins)
    |> normalize_emails()
  end

  defp collect_sms_numbers(rule, ownership, include_business?) do
    []
    |> maybe_concat(rule.notify_functional_owners, ownership.functional_phones)
    |> maybe_concat(include_business?, ownership.business_phones)
    |> Enum.reject(&(is_nil(&1) or &1 == ""))
    |> Enum.uniq()
  end

  defp resolve_enabled_chatops_channels(rule_channels) do
    status = DeliverySettings.chatops_status()

    rule_channels
    |> Enum.filter(fn ch ->
      Map.has_key?(@chatops_channel_map, ch) and
        match?(%{enabled?: true, ready?: true}, Map.get(status, ch))
    end)
    |> Enum.map(&Map.fetch!(@chatops_channel_map, &1))
    |> Enum.uniq()
  end

  defp resolve_ownership(context) do
    base =
      case fetch_domain(context) do
        %Domain{} = domain ->
          ownership_from_domain(domain)

        nil ->
          ownership_from_project(fetch_project_id(context))
      end

    tech_contacts = technical_contacts_from_context(context)
    all_functional_people = Enum.reject(base.functional_people ++ tech_contacts, &is_nil/1)

    %{
      base
      | functional_emails:
          normalize_emails(base.functional_emails ++ Enum.map(tech_contacts, &person_email/1)),
        functional_phones:
          normalize_strings(base.functional_phones ++ Enum.map(tech_contacts, &person_phone/1)),
        teams_handles:
          normalize_strings(Enum.map(all_functional_people, &Map.get(&1, :teams_handle))),
        slack_handles:
          normalize_strings(Enum.map(all_functional_people, &Map.get(&1, :slack_handle))),
        telegram_handles:
          normalize_strings(Enum.map(all_functional_people, &Map.get(&1, :telegram_handle))),
        owner_labels: normalize_strings(Enum.map(all_functional_people, &person_display_name/1))
    }
  end

  defp technical_contacts_from_context(context) do
    repo_contacts =
      case fetch_int(context, :project_repository_id) do
        nil ->
          []

        repo_id ->
          case Repo.get(ProjectRepository, repo_id) do
            nil ->
              []

            repo ->
              loaded = Ash.load!(repo, [:technical_owner], AshRunner.auth_opts())
              List.wrap(loaded.technical_owner)
          end
      end

    app_contacts =
      case fetch_int(context, :application_id) do
        nil ->
          []

        app_id ->
          case Repo.get(Application, app_id) do
            nil ->
              []

            app ->
              loaded =
                Ash.load!(app, [:technical_owner, :backup_contact], AshRunner.auth_opts())

              Enum.reject([loaded.technical_owner, loaded.backup_contact], &is_nil/1)
          end
      end

    repo_contacts ++ app_contacts
  end

  defp ownership_from_domain(%Domain{} = domain) do
    chain = Domains.domain_escalation_chain(domain)
    lvl1 = chain.level_1_project
    lvl2 = chain.level_2_organization
    lvl3 = chain.level_3_brand

    %{
      functional_people: Enum.reject([lvl1.pm_person, lvl1.po_person], &is_nil/1),
      functional_emails: normalize_emails([lvl1.pm_email, lvl1.po_email]),
      business_emails:
        normalize_emails([
          lvl2.manager && lvl2.manager.email,
          lvl3.brand_manager && lvl3.brand_manager.email
        ]),
      functional_phones:
        normalize_strings([
          lvl1.pm_person && lvl1.pm_person.phone,
          lvl1.po_person && lvl1.po_person.phone
        ]),
      business_phones:
        normalize_strings([
          lvl2.manager && lvl2.manager.phone,
          lvl3.brand_manager && lvl3.brand_manager.phone
        ]),
      teams_handles: [],
      slack_handles: [],
      telegram_handles: [],
      owner_labels: []
    }
  end

  defp ownership_from_project(nil) do
    %{
      functional_people: [],
      functional_emails: [],
      business_emails: [],
      functional_phones: [],
      business_phones: [],
      teams_handles: [],
      slack_handles: [],
      telegram_handles: [],
      owner_labels: []
    }
  end

  defp ownership_from_project(project_id) do
    case Repo.get(Project, project_id) do
      nil ->
        ownership_from_project(nil)

      project ->
        project =
          Ash.load!(
            project,
            [
              :project_manager,
              :product_owner,
              organization: [:manager, brand: :brand_manager]
            ],
            AshRunner.auth_opts()
          )

        org = project.organization
        brand = org && org.brand
        org_manager = org && org.manager
        brand_manager = brand && brand.brand_manager

        %{
          functional_people:
            Enum.reject([project.project_manager, project.product_owner], &is_nil/1),
          functional_emails:
            normalize_emails([
              person_email(project.project_manager),
              person_email(project.product_owner)
            ]),
          business_emails:
            normalize_emails([person_email(org_manager), person_email(brand_manager)]),
          functional_phones:
            normalize_strings([
              person_phone(project.project_manager),
              person_phone(project.product_owner)
            ]),
          business_phones:
            normalize_strings([person_phone(org_manager), person_phone(brand_manager)]),
          teams_handles: [],
          slack_handles: [],
          telegram_handles: [],
          owner_labels: []
        }
    end
  end

  defp person_display_name(%{first_name: first, last_name: last})
       when is_binary(first) or is_binary(last) do
    String.trim("#{first} #{last}")
  end

  defp person_display_name(_), do: nil

  defp person_email(%{email: email}), do: email
  defp person_email(_), do: nil

  defp person_phone(%{phone: phone}), do: phone
  defp person_phone(_), do: nil

  defp fetch_domain(context) do
    cond do
      is_struct(Map.get(context, :domain), Domain) ->
        context.domain

      id = fetch_int(context, :domain_id) ->
        Repo.get(Domain, id)

      repo = Map.get(context, :repository) ->
        if is_integer(Map.get(repo, :domain_id)), do: Repo.get(Domain, repo.domain_id), else: nil

      true ->
        nil
    end
  end

  defp fetch_project_id(context) do
    cond do
      id = fetch_int(context, :project_id) -> id
      repo = Map.get(context, :repository) -> Map.get(repo, :project_id)
      true -> nil
    end
  end

  defp fetch_int(map, key) do
    val = Map.get(map, key) || Map.get(map, Atom.to_string(key))
    if is_integer(val), do: val, else: nil
  end

  defp list_security_admin_emails do
    User
    |> where([u], u.role == :admin and not is_nil(u.email))
    |> select([u], u.email)
    |> Repo.all()
    |> normalize_emails()
  end

  defp maybe_concat(list, true, items), do: list ++ items
  defp maybe_concat(list, false, _items), do: list

  defp normalize_emails(list) do
    list
    |> Enum.filter(&(is_binary(&1) and String.trim(&1) != ""))
    |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
    |> Enum.uniq()
  end

  defp normalize_strings(list) do
    list
    |> Enum.filter(&(is_binary(&1) and String.trim(&1) != ""))
    |> Enum.map(&String.trim/1)
    |> Enum.uniq()
  end
end
