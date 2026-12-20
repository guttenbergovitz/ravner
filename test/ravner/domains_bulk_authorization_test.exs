defmodule Ravner.DomainsBulkAuthorizationTest do
  use Ravner.DataCase, async: false

  alias Ravner.AccountsFixtures
  alias Ravner.Domains
  alias Ravner.Domains.Domain
  alias Ravner.Inventory
  alias Ravner.Repo

  setup do
    admin = AccountsFixtures.user_fixture(%{role: :admin})

    {:ok, organization} =
      Inventory.create_organization(
        %{name: unique_name("owned-org"), slug: unique_name("owned")},
        actor: admin
      )

    {:ok, domain_a} =
      Domains.create_domain(
        %{name: unique_domain("a"), organization_id: organization.id},
        actor: admin
      )

    {:ok, domain_b} =
      Domains.create_domain(
        %{name: unique_domain("b"), organization_id: organization.id},
        actor: admin
      )

    %{admin: admin, organization: organization, domains: [domain_a, domain_b]}
  end

  test "bulk delete requires an actor", %{domains: [domain_a | _]} do
    assert {:error, :actor_required} = Domains.bulk_delete([domain_a.id])
    assert Repo.get(Domain, domain_a.id) != nil
  end

  for role <- [:editor, :viewer, :organization_manager] do
    test "bulk delete is forbidden for #{role} and deletes nothing", %{
      admin: admin,
      organization: organization,
      domains: domains
    } do
      user = AccountsFixtures.user_fixture(%{role: unquote(role)})

      if unquote(role) == :organization_manager do
        {:ok, person} =
          Inventory.create_person(
            %{
              first_name: "Scoped",
              last_name: "Manager",
              email: user.email,
              user_id: user.id
            },
            actor: admin
          )

        {:ok, _} = Inventory.assign_organization_manager(organization, person.id, actor: admin)
      end

      ids = Enum.map(domains, & &1.id)

      assert {:error, :forbidden} = Domains.bulk_delete(ids, actor: user)

      for domain <- domains do
        assert Repo.get(Domain, domain.id) != nil
      end
    end
  end

  test "bulk delete by admin deletes every selected domain", %{
    admin: admin,
    domains: domains
  } do
    ids = Enum.map(domains, & &1.id)

    assert {:ok, 2} = Domains.bulk_delete(ids, actor: admin)

    for domain <- domains do
      assert Repo.get(Domain, domain.id) == nil
    end
  end

  defp unique_name(prefix), do: "#{prefix}-#{System.unique_integer([:positive])}"
  defp unique_domain(prefix), do: "#{prefix}-#{System.unique_integer([:positive])}.example.com"
end
