defmodule Ravner.Governance.VersionActorTest do
  use Ravner.DataCase, async: true

  alias Ravner.Accounts.{ApiToken, User, UserInviteResource, UserResource}
  alias Ravner.Domains
  alias Ravner.Domains.Domain
  alias Ravner.Governance.VersionActor
  alias Ravner.Inventory
  alias Ravner.Notifications.Rule

  alias Ravner.Inventory.{
    Application,
    ArchitectureConstraint,
    Brand,
    BusinessCapability,
    Datastore,
    ExternalService,
    HostingEnvironment,
    InfrastructureNode,
    NetworkAccess,
    Organization,
    Person,
    Project,
    ProjectRole,
    Registrar,
    ValueStream
  }

  import Ravner.AccountsFixtures

  @paper_trailed_version_resources [
    UserResource.Version,
    UserInviteResource.Version,
    ApiToken.Version,
    Domain.Version,
    Brand.Version,
    Organization.Version,
    Project.Version,
    Person.Version,
    ProjectRole.Version,
    Application.Version,
    Registrar.Version,
    HostingEnvironment.Version,
    NetworkAccess.Version,
    ExternalService.Version,
    ValueStream.Version,
    BusinessCapability.Version,
    Datastore.Version,
    InfrastructureNode.Version,
    ArchitectureConstraint.Version,
    Rule.Version
  ]

  # The global change is wired into the version resource by the mixin, so the
  # tests go through its real `:create` action.
  defp version_changeset(actor) do
    Application.Version
    |> Ash.Changeset.for_create(:create, %{}, actor: actor)
  end

  describe "change/3" do
    test "records the id of a user actor" do
      changeset = version_changeset(%User{id: 42, role: :admin})

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == 42
    end

    test "records the id of a scope-shaped actor" do
      changeset = version_changeset(%{user: %User{id: 7}})

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == 7
    end

    test "keeps the id of virtual service actors" do
      changeset = version_changeset(%User{id: 0, role: :admin})

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == 0
    end

    test "records nil for the anonymous system actor" do
      changeset = version_changeset(Ravner.Governance.AshRunner.system_actor())

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == nil
    end
  end

  describe "label/1" do
    test "prefers the email of the loaded actor" do
      assert VersionActor.label(%{actor_id: 1, actor: %{email: "admin@example.com"}}) ==
               "admin@example.com"

      # `Ravner.Accounts.UserResource` stores emails as case-insensitive strings.
      assert VersionActor.label(%{
               actor_id: 1,
               actor: %{email: Ash.CiString.new("J@Example.com")}
             }) ==
               "J@Example.com"
    end

    test "falls back to the recorded id for deleted users" do
      assert VersionActor.label(%{actor_id: 12, actor: nil}) == "User #12"
      assert VersionActor.label(%{actor_id: 12, actor: %Ash.NotLoaded{}}) == "User #12"
    end

    test "names the virtual API and MCP service actors" do
      assert VersionActor.label(%{actor_id: 0, actor: nil}) == "API / MCP service"
    end

    test "labels versions without an actor as system" do
      assert VersionActor.label(%{actor_id: nil, actor: nil}) == "System"
    end
  end

  describe "rollout across all paper-trailed governance resources" do
    test "every paper-trailed version resource records actor_id on create" do
      actor = %User{id: 99, role: :admin}

      for version_resource <- @paper_trailed_version_resources do
        changeset = Ash.Changeset.for_create(version_resource, :create, %{}, actor: actor)

        assert Ash.Changeset.get_attribute(changeset, :actor_id) == 99,
               "Expected #{inspect(version_resource)} to record actor_id via VersionActor mixin"
      end
    end

    test "persists and loads the acting user for Domain, Brand, and Organization versions" do
      admin = user_fixture(%{role: :admin})

      {:ok, brand} =
        Inventory.create_brand(%{name: "Audit Brand", slug: "audit-brand"}, actor: admin)

      assert [brand_version | _] = Inventory.list_brand_versions(brand.id)
      assert brand_version.actor_id == admin.id
      assert VersionActor.label(brand_version) == admin.email

      {:ok, org} =
        Inventory.create_organization(
          %{name: "Audit Org", slug: "audit-org", brand_id: brand.id},
          actor: admin
        )

      assert [org_version | _] = Inventory.list_organization_versions(org.id)
      assert org_version.actor_id == admin.id
      assert VersionActor.label(org_version) == admin.email

      {:ok, domain} = Domains.create_domain(%{name: "audit-actor-test.example"}, actor: admin)
      assert [domain_version | _] = Domains.list_domain_versions(domain.id)
      assert domain_version.actor_id == admin.id
      assert VersionActor.label(domain_version) == admin.email
    end
  end

  describe "impersonated_by_id" do
    alias Ravner.Governance.Impersonation

    setup do
      on_exit(fn -> Impersonation.put(nil) end)
      :ok
    end

    test "records the masquerading administrator next to the acting user" do
      Impersonation.put(99)

      changeset = version_changeset(%User{id: 42, role: :user})

      assert Ash.Changeset.get_attribute(changeset, :actor_id) == 42
      assert Ash.Changeset.get_attribute(changeset, :impersonated_by_id) == 99
    end

    test "is nil for a change made without masquerading" do
      Impersonation.put(nil)

      changeset = version_changeset(%User{id: 42, role: :user})

      assert Ash.Changeset.get_attribute(changeset, :impersonated_by_id) == nil
    end

    test "does not leak into another process" do
      Impersonation.put(99)

      other =
        Task.async(fn ->
          version_changeset(%User{id: 42, role: :user})
          |> Ash.Changeset.get_attribute(:impersonated_by_id)
        end)

      assert Task.await(other) == nil
    end
  end
end
