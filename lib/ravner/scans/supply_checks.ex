defmodule Ravner.Scans.SupplyChecks do
  @moduledoc """
  Licence and IaC results for one repository scan, with coverage.

  Each check states what it could read. A result is `complete` only when every
  input was read and classified. Anything else is `partial` and lists its `gaps`,
  so a missing check never reads as a pass.

    * licence: only `composer.lock` carries licences in the lockfile. `package-lock.json`
      has none, so its packages count as `missing`.
    * IaC: audits the files it was given. Discovery of workflow files is the
      caller's job, and its gaps are passed in.
  """

  alias Ravner.Scans.{IacAuditor, License}

  @licence_lockfiles %{"composer.lock" => :composer, "package-lock.json" => :npm}

  @doc """
  Builds the `supply_checks` map from `[{filename, content}]` lockfiles.
  Returns `%{"license" => ..., "iac" => ...}`.
  """
  @spec build([{String.t(), String.t()}], [{String.t(), String.t()}], [String.t()], keyword()) ::
          map()
  def build(lockfiles, iac_files, iac_gaps, opts \\ []) do
    %{
      "license" => license(lockfiles, opts),
      "iac" => iac(iac_files, iac_gaps)
    }
  end

  @doc """
  Licence check over lockfile contents.

  `:registry` is a `fn name, version -> {:ok, licence | nil} | {:error, reason} end`
  used for npm packages whose lockfile has no licence. Without it, those packages
  stay `missing` and the check is partial.
  """
  @spec license([{String.t(), String.t()}], keyword()) :: map()
  def license(lockfiles, opts \\ []) do
    registry = Keyword.get(opts, :registry)

    {components, gaps} =
      Enum.reduce(lockfiles, {[], []}, fn {name, content}, {acc, gaps} ->
        case {Map.get(@licence_lockfiles, name), decode(content)} do
          {nil, _} ->
            {acc, gaps ++ ["#{name}: lockfile does not record licences"]}

          {_, {:error, _}} ->
            {acc, gaps ++ ["#{name}: could not be decoded"]}

          {:composer, {:ok, lock}} ->
            {acc ++ License.from_composer_lock(lock), gaps}

          {:npm, {:ok, lock}} ->
            {filled, lookup_gaps} = fill_npm(License.from_npm_lock(lock), registry)

            file_gap =
              if registry,
                do: [],
                else: ["package-lock.json: lockfile does not record licences"]

            {acc ++ filled, gaps ++ file_gap ++ lookup_gaps}
        end
      end)

    findings = License.analyze(components)
    summary = License.summary(findings)

    open =
      Enum.filter(findings, &(&1.category in [:copyleft, :unknown, :missing]))

    gaps =
      gaps ++
        if(summary.missing > 0, do: ["#{summary.missing} package(s) without a licence"], else: []) ++
        if(summary.unknown > 0,
          do: ["#{summary.unknown} package(s) with an unrecognised licence"],
          else: []
        )

    %{
      "coverage" => if(gaps == [], do: "complete", else: "partial"),
      "gaps" => gaps,
      "summary" => Map.new(summary, fn {k, v} -> {to_string(k), v} end),
      "findings" =>
        Enum.map(open, fn f ->
          %{
            "name" => f.name,
            "version" => f.version,
            "license" => f.license,
            "category" => to_string(f.category)
          }
        end)
    }
  end

  @doc "IaC check over `[{path, content}]`, with gaps from the caller's discovery."
  @spec iac([{String.t(), String.t()}], [String.t()]) :: map()
  def iac(files, discovery_gaps) do
    issues =
      files
      |> Map.new()
      |> IacAuditor.audit_files()

    audited = files |> Enum.map(&elem(&1, 0)) |> Enum.filter(&IacAuditor.auditable?/1)

    %{
      "coverage" => if(discovery_gaps == [], do: "complete", else: "partial"),
      "gaps" => discovery_gaps,
      "files" => audited,
      "issues" =>
        Enum.map(issues, fn i ->
          %{
            "file" => i.file_path,
            "line" => i.line_number,
            "rule" => i.rule_id,
            "severity" => i.severity,
            "title" => i.title,
            "message" => i.message
          }
        end)
    }
  end

  # npm lockfiles carry no licence. With a registry, fill the missing ones; failures
  # are summarised as one gap, so a long list of errors stays readable.
  defp fill_npm(components, nil), do: {components, []}

  defp fill_npm(components, registry) do
    {filled, errors} =
      Enum.map_reduce(components, [], fn
        %{license: nil} = c, errors ->
          case registry.(c.name, c.version) do
            {:ok, license} -> {%{c | license: license}, errors}
            {:error, reason} -> {c, [reason | errors]}
          end

        c, errors ->
          {c, errors}
      end)

    gaps =
      case Enum.uniq(errors) do
        [] ->
          []

        [first | _] = reasons ->
          [
            "#{length(errors)} npm licence lookup(s) failed (e.g. #{first}); #{length(reasons)} distinct reason(s)"
          ]
      end

    {filled, gaps}
  end

  defp decode(content) when is_binary(content) do
    case Jason.decode(content) do
      {:ok, %{} = map} -> {:ok, map}
      _ -> {:error, :invalid}
    end
  end

  defp decode(_), do: {:error, :invalid}
end
