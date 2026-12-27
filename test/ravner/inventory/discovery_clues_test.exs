defmodule Ravner.Inventory.DiscoveryCluesTest do
  use Ravner.DataCase, async: false

  import Ravner.AccountsFixtures

  alias Ravner.Accounts.Scope
  alias Ravner.{Domains, Inventory, Repo}
  alias Ravner.Domains.DnsRecord
  alias Ravner.Inventory.DiscoveryClues

  setup do
    %{admin: user_fixture(%{role: :admin})}
  end

  defp domain(ctx, name, metadata \\ %{}) do
    {:ok, domain} =
      Domains.create_domain(%{name: name, lifecycle_state: :active}, actor: ctx.admin)

    if metadata != %{}, do: {:ok, _} = Domains.upsert_domain_metadata(domain.id, metadata)
    domain
  end

  defp related(domain, opts \\ []) do
    for m <- Map.get(DiscoveryClues.related(opts), domain.id, []), do: {m.name, m.reasons}
  end

  test "finds the www twin, a redirect, an alias and a shared certificate, from both sides",
       ctx do
    shop = domain(ctx, "shop.example.com")
    twin = domain(ctx, "www.shop.example.com")
    moved = domain(ctx, "sklep.example.org", %{final_url: "https://shop.example.com/start"})
    cert = domain(ctx, "cert.example.net", %{ssl_subject: "CN=shop.example.com, O=Acme Inc."})
    alias_domain = domain(ctx, "alias.example.net")
    now = DateTime.utc_now(:second)

    Repo.insert_all(DnsRecord, [
      %{
        domain_id: alias_domain.id,
        type: "CNAME",
        value: "Shop.example.com.",
        inserted_at: now,
        updated_at: now
      }
    ])

    assert related(shop) == [
             {"alias.example.net", ["DNS alias (CNAME)"]},
             {"cert.example.net", ["shared certificate"]},
             {"sklep.example.org", ["redirect"]},
             {"www.shop.example.com", ["www address"]}
           ]

    for d <- [twin, moved, cert, alias_domain], do: assert([{"shop.example.com", _}] = related(d))
  end

  test "common libraries, wildcard certificates and shared hosting are not clues", ctx do
    ip = ["203.0.113.7"]

    common = %{
      ip_v4: ip,
      ssl_subject: "CN=*.example.com",
      js_assets: ["https://cdn.example.net/jquery-migrate.min.js"]
    }

    [first | _] = for n <- 1..4, do: domain(ctx, "host#{n}.example.com", common)
    assert related(first) == []
  end

  test "a built script file is a strong clue, a rarely shared address a weak one", ctx do
    a =
      domain(ctx, "a.example.com", %{
        ip_v4: ["203.0.113.9"],
        js_assets: ["https://a.example.com/assets/app-3f9a1c2b.js?v=1"]
      })

    domain(ctx, "script.example.com", %{
      js_assets: ["https://script.example.com/static/app-3f9a1c2b.js"]
    })

    domain(ctx, "address.example.com", %{ip_v4: ["203.0.113.9"]})

    assert [%{name: "script.example.com", strong?: true}, %{name: "address.example.com"} = weak] =
             DiscoveryClues.related()[a.id]

    refute weak.strong?
  end

  test "a limited scope never reveals a domain outside it", ctx do
    shop = domain(ctx, "shop.example.com")
    domain(ctx, "www.shop.example.com")
    scope = %Scope{global?: false, domain_ids: [shop.id]}
    assert related(shop, scope: scope) == []
  end

  test "accepting a clue links the application as an assumption, and only when clues agree",
       ctx do
    shop = domain(ctx, "shop.example.com")
    twin = domain(ctx, "www.shop.example.com")
    stranger = domain(ctx, "stranger.example.net")

    {:ok, %{application_id: app_id}} =
      Inventory.record_discovery(shop, %{"application_name" => "Shop"}, actor: ctx.admin)

    assert {:ok, note} = Inventory.accept_discovery_clue(twin, app_id, actor: ctx.admin)
    assert note.certainty == "assumed"
    assert note.body == "Probably Shop, like shop.example.com: www address."
    assert [%{application_id: ^app_id}] = Inventory.list_domain_applications(twin.id)

    assert {:error, :no_clue} =
             Inventory.accept_discovery_clue(stranger, app_id, actor: ctx.admin)

    viewer = user_fixture(%{role: :viewer})
    third = domain(ctx, "third.example.net", %{final_url: "https://shop.example.com"})
    assert {:error, _} = Inventory.accept_discovery_clue(third, app_id, actor: viewer)
    assert Inventory.list_domain_applications(third.id) == []
  end

  test "the person named as the source answers without editor rights; others cannot", ctx do
    kasia = user_fixture(%{role: :project_manager})
    other = user_fixture(%{role: :project_manager})

    {:ok, person} =
      case Repo.get_by(Ravner.Inventory.Person, user_id: kasia.id) do
        nil ->
          Inventory.create_person(
            %{first_name: "Kasia", last_name: "N", email: kasia.email, user_id: kasia.id},
            actor: ctx.admin
          )

        person ->
          {:ok, person}
      end

    shop = domain(ctx, "shop.example.com")

    {:ok, note} =
      Inventory.record_discovery(
        shop,
        %{
          "application_name" => "Shop",
          "source" => Inventory.discovery_person_label(person)
        },
        actor: ctx.admin
      )

    assert note.source_person_id == person.id
    assert [%{id: id, domain: %{name: "shop.example.com"}}] = waiting(kasia)
    assert id == note.id
    assert waiting(other) == []

    assert {:error, :forbidden} = Inventory.deny_discovery_note(note, actor: other)
    assert {:error, :forbidden} = Inventory.delete_discovery_note(note, actor: kasia)

    assert {:ok, %{certainty: "denied"}} = Inventory.deny_discovery_note(note, actor: kasia)
    assert waiting(kasia) == []

    assert [%{step: :assumed, question: "It is not Shop. What runs here then?"}] =
             Ravner.Inventory.DiscoveryProgress.rows(domain_id: shop.id)
  end

  defp waiting(user), do: Inventory.list_discovery_notes_waiting_for(user)
end
