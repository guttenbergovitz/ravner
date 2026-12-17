defmodule Ravner.Policy.Evidence do
  @moduledoc """
  Evidence state of a scan: how much of the dependency set was actually checked.

  Port of angry-turnip `ValidateEvidence`. States:

    * `:complete`: every package was checked, none failed or unsupported.
    * `:partial`: some packages failed lookup or are unsupported. Other results are real.
    * `:unverified`: nothing was checked (no dependencies, or all excluded).
    * `:invalid`: counters contradict each other or are negative. The scan
      result cannot be trusted at all.

    * `:not_assessed`: no scan counts were supplied. Not a pass; `evaluate/3`
      treats it as "no evidence provided" and does not override decisions.

  Packages excluded on purpose (`skipped`) are reported but do not make a scan
  partial. They are a scope decision, not a lookup failure.
  """

  @type state :: :complete | :partial | :unverified | :invalid | :not_assessed

  @doc """
  Assesses scan counts. Required keys: `total`, `scanned`, `failed`, `skipped`,
  `unsupported`. Optional: `duplicates` (default 0), `limitations` (list of
  strings, default []).
  """
  @spec assess(map() | nil) :: {state(), [String.t()]}
  def assess(nil), do: {:not_assessed, ["scan coverage was not provided"]}

  def assess(%{} = c) do
    total = c.total
    scanned = c.scanned
    failed = c.failed
    skipped = c.skipped
    unsupported = c.unsupported
    duplicates = Map.get(c, :duplicates, 0)
    limitations = Map.get(c, :limitations, [])
    sum = scanned + failed + skipped + unsupported

    cond do
      Enum.any?([total, scanned, failed, skipped, unsupported, duplicates], &(&1 < 0)) ->
        {:invalid, ["Scan coverage contains negative counters."]}

      duplicates > 0 ->
        {:invalid, ["#{duplicates} duplicate dependency identit(y/ies) in the scan result."]}

      total > 0 and sum != total ->
        {:invalid,
         [
           "Inconsistent scan coverage: scanned(#{scanned}) + failed(#{failed}) + skipped(#{skipped}) + unsupported(#{unsupported}) != total(#{total})."
         ]}

      total == 0 and sum > 0 ->
        {:invalid, ["Inconsistent scan coverage: total is 0 while status counters are non-zero."]}

      total == 0 ->
        {:unverified, ["No dependencies were evaluated in this scan."]}

      failed > 0 or unsupported > 0 ->
        {:partial, notes(limitations, failed, unsupported, skipped)}

      scanned == 0 ->
        {:unverified,
         notes(limitations, failed, unsupported, skipped) ++
           ["Zero packages were evaluated (all dependencies were excluded from scope)."]}

      true ->
        {:complete, notes(limitations, failed, unsupported, skipped)}
    end
  end

  defp notes(limitations, failed, unsupported, skipped) do
    limitations ++
      if(failed > 0, do: ["#{failed} package(s) failed vulnerability lookup."], else: []) ++
      if(unsupported > 0,
        do: ["#{unsupported} package(s) could not be resolved or are unsupported."],
        else: []
      ) ++
      if(skipped > 0,
        do: ["#{skipped} package(s) were intentionally excluded from scope."],
        else: []
      )
  end
end
