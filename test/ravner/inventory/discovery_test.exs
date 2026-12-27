defmodule Ravner.Inventory.DiscoveryTest do
  use Ravner.DataCase, async: false

  import Ravner.AccountsFixtures

  alias Ravner.{Domains, Inventory}

  setup do
    admin = user_fixture(%{role: :admin})

    {:ok, org} =
      Inventory.create_organization(%{name: "Org", slug: "discovery-org"}, actor: admin)

    {:ok, project} =
      Inventory.create_project(
        %{name: "Shop", slug: "shop-project", organization_id: org.id},
        actor: admin
      )

    {:ok, domain} =
      Domains.create_domain(%{name: "discovery.example.com", project_id: project.id},
        actor: admin
      )

    %{admin: admin, domain: domain, project: project}
  end

  test "an application name alone creates it on the domain, in its project, with nothing assumed",
       %{admin: admin, domain: domain, project: project} do
    {:ok, note} =
      Inventory.record_discovery(domain, %{"application_name" => " Sklep główny "}, actor: admin)

    app = Inventory.get_application!(note.application_id)
    assert %{name: "Sklep główny", slug: "sklep-glowny"} = app
    assert app.project_id == project.id
    assert {app.app_type, app.criticality, app.code_custody} == {"unknown", "unknown", "unknown"}
    assert [%{application_id: id}] = Inventory.list_domain_applications(domain.id)
    assert id == app.id

    assert note.body == "Sklep główny runs here."
    assert note.certainty == "assumed"
    assert note.recorded_by_id == admin.id
    assert note.confirmed_at == nil
  end

  test "knowledge without an application is kept and shows up once one is linked", ctx do
    {:ok, note} =
      Inventory.record_discovery(
        ctx.domain,
        %{"body" => "Ask Kasia, she launched it", "source" => "Marek from the agency"},
        actor: ctx.admin
      )

    assert {note.application_id, note.source_name, note.source_person_id} ==
             {nil, "Marek from the agency", nil}

    assert Inventory.list_applications() == []
    assert [%{id: id}] = Inventory.list_discovery_notes_for_application(0, [ctx.domain.id])
    assert id == note.id
  end

  test "the source is linked to the directory only when it is one person", ctx do
    person = fn email ->
      {:ok, p} =
        Inventory.create_person(
          %{first_name: "Kasia", last_name: "Nowak", email: email},
          actor: ctx.admin
        )

      p
    end

    source = fn text ->
      {:ok, note} =
        Inventory.record_discovery(ctx.domain, %{"body" => "x", "source" => text},
          actor: ctx.admin
        )

      {note.source_name, note.source_person_id}
    end

    first = person.("k1@example.com")
    assert source.("kasia nowak") == {"Kasia Nowak", first.id}

    second = person.("k2@example.com")
    assert source.("Kasia Nowak") == {"Kasia Nowak", nil}
    assert source.(Inventory.discovery_person_label(second)) == {"Kasia Nowak", second.id}
  end

  test "a name already in use is refused and nothing is stored", ctx do
    {:ok, app} =
      Inventory.create_application(%{name: "Portal", slug: "portal"}, actor: ctx.admin)

    assert {:error, {:application_exists, %{id: id}}} =
             Inventory.record_discovery(
               ctx.domain,
               %{"application_name" => "portal", "body" => "x"},
               actor: ctx.admin
             )

    assert id == app.id
    assert Inventory.list_discovery_notes_for_domain(ctx.domain.id) == []
    assert Inventory.list_domain_applications(ctx.domain.id) == []
  end

  test "a note that cannot be stored takes the new application back with it", ctx do
    assert {:error, _} =
             Inventory.record_discovery(
               ctx.domain,
               %{"application_name" => "Half done", "source" => String.duplicate("a", 300)},
               actor: ctx.admin
             )

    assert Inventory.list_applications() == []
  end

  test "empty answers and names without a usable character are refused", ctx do
    assert {:error, :empty} =
             Inventory.record_discovery(ctx.domain, %{"body" => "  "}, actor: ctx.admin)

    assert {:error, :invalid_name} =
             Inventory.record_discovery(ctx.domain, %{"application_name" => "!!!"},
               actor: ctx.admin
             )
  end

  test "confirming stores who and when; a viewer can neither record nor confirm", ctx do
    viewer = user_fixture(%{role: :viewer})

    assert {:error, :forbidden} =
             Inventory.record_discovery(ctx.domain, %{"body" => "x"}, actor: viewer)

    {:ok, note} = Inventory.record_discovery(ctx.domain, %{"body" => "x"}, actor: ctx.admin)
    assert {:error, :forbidden} = Inventory.confirm_discovery_note(note, actor: viewer)
    assert {:error, :forbidden} = Inventory.delete_discovery_note(note, actor: viewer)

    {:ok, confirmed} = Inventory.confirm_discovery_note(note, actor: ctx.admin)
    assert confirmed.certainty == "confirmed"
    assert confirmed.confirmed_by_id == ctx.admin.id
    assert %DateTime{} = confirmed.confirmed_at
  end

  test "deleting the application keeps what was said about the domain", ctx do
    {:ok, note} =
      Inventory.record_discovery(ctx.domain, %{"application_name" => "Old shop"},
        actor: ctx.admin
      )

    app = Inventory.get_application!(note.application_id)
    {:ok, _} = Inventory.delete_application(app, actor: ctx.admin)

    assert [%{application_id: nil, body: "Old shop runs here."}] =
             Inventory.list_discovery_notes_for_domain(ctx.domain.id)
  end

  test "a contractor is added once and later answers fill in the same application", ctx do
    record = &Inventory.record_discovery(ctx.domain, &1, actor: ctx.admin)

    {:ok, first} = record.(%{"application_name" => "Portal", "app_type" => "portal"})
    {:ok, second} = record.(%{"application_name" => "portal", "maintainer" => "Agency X"})
    {:ok, _} = record.(%{"application_name" => "Portal", "maintainer" => "agency x"})

    assert second.application_id == first.application_id
    assert second.body == "Portal runs here. Agency X maintains it."
    app = Inventory.get_application!(first.application_id)
    assert %{app_type: "portal", maintainer_organization: %{type: :contractor} = agency} = app
    assert length(Inventory.list_organizations()) == 2

    # The owner is the company of the project, not the contractor.
    assert [%{name: "Org"}] = Inventory.application_owners(app)

    assert [%{id: id}] = Inventory.list_applications(maintainer_organization_id: agency.id)
    assert id == app.id

    {:ok, _} = Inventory.delete_organization(agency, actor: ctx.admin)
    assert Inventory.get_application!(app.id).maintainer_organization_id == nil
  end

  test "a company needs an application and a usable name, and nothing is left behind", ctx do
    record = &Inventory.record_discovery(ctx.domain, &1, actor: ctx.admin)

    assert {:error, :maintainer_without_application} =
             record.(%{"maintainer" => "Agency X", "body" => "x"})

    assert {:error, :invalid_maintainer} =
             record.(%{"application_name" => "Portal", "maintainer" => "!!!"})

    assert {:error, _} =
             record.(%{
               "application_name" => "Portal",
               "maintainer" => "Agency X",
               "source" => String.duplicate("a", 300)
             })

    assert [%{name: "Org"}] = Inventory.list_organizations()
  end
end
