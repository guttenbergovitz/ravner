defmodule Ravner.Inventory.DiscoveryProgressTest do
  use Ravner.DataCase, async: false

  import Ravner.AccountsFixtures

  alias Ravner.{Domains, Inventory}
  alias Ravner.Inventory.DiscoveryProgress

  setup do
    %{admin: user_fixture(%{role: :admin})}
  end

  defp domain(ctx, name, attrs \\ %{}) do
    {:ok, domain} =
      Domains.create_domain(Map.merge(%{name: name, lifecycle_state: :active}, attrs),
        actor: ctx.admin
      )

    domain
  end

  defp record(ctx, domain, params) do
    {:ok, note} = Inventory.record_discovery(domain, params, actor: ctx.admin)
    note
  end

  defp row(domain), do: hd(DiscoveryProgress.rows(domain_id: domain.id))

  test "every answer moves the domain one step and changes the question", ctx do
    domain = domain(ctx, "steps.example.com")
    assert %{step: :unknown, ask: %{kind: :nobody}} = row(domain)

    record(ctx, domain, %{"body" => "Kasia launched it", "source" => "Marek"})
    assert %{step: :lead, ask: %{kind: :name, label: "Marek"}} = row(domain)

    note = record(ctx, domain, %{"application_name" => "Portal", "source" => "Kasia"})
    assert %{step: :assumed, ask: %{label: "Kasia"}, question: question} = row(domain)
    assert question == "Is it really Portal?"

    {:ok, _} = Inventory.confirm_discovery_note(note, actor: ctx.admin)
    assert %{step: :company, ask: %{label: "Kasia"}} = row(domain)

    {:ok, org} =
      Inventory.create_organization(%{name: "Acme", slug: "acme-steps"}, actor: ctx.admin)

    {:ok, domain} = Domains.update_domain(domain, %{organization_id: org.id}, actor: ctx.admin)
    assert %{step: :caretaker} = row(domain)

    # The contractor counts as the caretaker and is the one to ask about the code.
    record(ctx, domain, %{"application_name" => "Portal", "maintainer" => "Agency X"})
    assert %{step: :code, ask: %{kind: :company, label: "Agency X"}} = row(domain)

    app = Inventory.get_application!(note.application_id)
    {:ok, _} = Inventory.update_application(app, %{code_custody: "agency"}, actor: ctx.admin)
    assert %{step: :done, question: nil, ask: nil} = row(domain)
  end

  test "code held outside is an open question until the company is known", ctx do
    {:ok, org} =
      Inventory.create_organization(%{name: "Acme", slug: "acme-custody"}, actor: ctx.admin)

    {:ok, person} =
      Inventory.create_person(%{first_name: "Ola", last_name: "Lis", email: "ola@example.com"},
        actor: ctx.admin
      )

    domain = domain(ctx, "custody.example.com", %{organization_id: org.id})

    {:ok, app} =
      Inventory.create_application(
        %{name: "Shop", slug: "shop", code_custody: "agency", technical_owner_id: person.id},
        actor: ctx.admin
      )

    {:ok, _} = Inventory.link_application_domain(app.id, domain.id, actor: ctx.admin)
    # Linked by hand, without a note: not treated as a doubt.
    assert %{step: :code, ask: %{kind: :person, label: "Ola Lis"}} = row(domain)
  end

  test "questions are grouped by whom to ask, a company when no person is named", ctx do
    {:ok, org} =
      Inventory.create_organization(%{name: "Acme", slug: "acme-group"}, actor: ctx.admin)

    for n <- 1..2, do: domain(ctx, "company#{n}.example.com", %{organization_id: org.id})
    domain(ctx, "nobody.example.com")
    domain(ctx, "moved.example.com", %{lifecycle_state: :redirect_internal})
    domain(ctx, "old.example.com", %{lifecycle_state: :abandoned})

    rows = DiscoveryProgress.rows()
    assert %{unknown: 3, done: 0} = DiscoveryProgress.counts(rows)

    assert [{%{kind: :company, label: "Acme"}, [_, _]}, {%{kind: :nobody}, [_]}] =
             DiscoveryProgress.by_contact(rows)
  end
end
