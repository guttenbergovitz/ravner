defmodule Ravner.Governance.ComplianceScope do
  @moduledoc """
  Records which regulations the organization is legally subject to, and why.

  Per framework:
    * `applicable` - `true` (subject), `false` (not subject), or `nil` (not yet assessed).
      `nil` is treated as applicable so nothing is hidden before an assessment is made.
    * `basis` - the legal reason, chosen from `bases/1`.
    * `note` - free text for the assessor (e.g. the Annex I sector or the size calculation).

  Stored in `DeliverySettings` key/value rows, keys `compliance_scope.<framework>.<field>`.
  """

  alias Ravner.DeliverySettings

  @frameworks ~w(iso27001 nis2 dora)

  @bases %{
    "iso27001" => [
      {"voluntary_certification", "Voluntary certification"},
      {"customer_contract", "Required by customer contract"},
      {"internal_policy", "Internal policy"}
    ],
    "nis2" => [
      {"essential_entity", "Essential entity (Annex I sector, large)"},
      {"important_entity", "Important entity (Annex I/II sector, medium or large)"},
      {"below_size_threshold", "Below NIS2 size threshold (micro/small)"},
      {"outside_sectors", "Not in an Annex I/II sector"}
    ],
    "dora" => [
      {"financial_entity", "Financial entity under DORA Art. 2"},
      {"ict_third_party_provider", "ICT third-party service provider to financial entities"},
      {"not_financial_entity", "Not a financial entity or ICT provider to one"}
    ]
  }

  @type entry :: %{applicable: boolean() | nil, basis: String.t() | nil, note: String.t() | nil}
  @type t :: %{String.t() => entry()}

  @doc "Frameworks that have a scope entry."
  def frameworks, do: @frameworks

  @doc "Selectable legal bases for a framework, as `{value, label}` tuples."
  def bases(framework), do: Map.get(@bases, framework, [])

  @doc "Loads the scope for all frameworks."
  @spec get() :: t()
  def get do
    Map.new(@frameworks, fn fw ->
      {fw,
       %{
         applicable: parse_applicable(DeliverySettings.get(key(fw, "applicable"))),
         basis: blank_to_nil(DeliverySettings.get(key(fw, "basis"))),
         note: blank_to_nil(DeliverySettings.get(key(fw, "note")))
       }}
    end)
  end

  @doc """
  Saves the entry for one framework. `applicable` is `true`, `false` or `nil`.
  Returns `:ok` or `{:error, :unknown_framework}`.
  """
  @spec put(String.t(), boolean() | nil, String.t() | nil, String.t() | nil) ::
          :ok | {:error, :unknown_framework}
  def put(framework, applicable, basis, note) when framework in @frameworks do
    basis = if basis in Enum.map(bases(framework), &elem(&1, 0)), do: basis, else: nil

    DeliverySettings.set(key(framework, "applicable"), encode_applicable(applicable))
    DeliverySettings.set(key(framework, "basis"), basis || "")
    DeliverySettings.set(key(framework, "note"), String.trim(note || ""))
    :ok
  end

  def put(_framework, _applicable, _basis, _note), do: {:error, :unknown_framework}

  @doc "Human label for a stored basis value."
  def basis_label(framework, basis) do
    Enum.find_value(bases(framework), fn {value, label} -> value == basis && label end)
  end

  @doc "Whether a framework should be evaluated (not explicitly out of scope)."
  def in_scope?(%{applicable: false}), do: false
  def in_scope?(_), do: true

  defp key(framework, field), do: "compliance_scope.#{framework}.#{field}"

  defp parse_applicable("true"), do: true
  defp parse_applicable("false"), do: false
  defp parse_applicable(_), do: nil

  defp encode_applicable(true), do: "true"
  defp encode_applicable(false), do: "false"
  defp encode_applicable(nil), do: ""

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value
end
