defmodule Ravner.Policy.Baseline do
  @moduledoc """
  Baseline snapshot and delta analysis: which findings were already known, which
  are new, and which were resolved.

  Port of angry-turnip `internal/policy/baseline.go`. A baseline records what was
  observed; it is not a risk acceptance. Acceptances live in `Ravner.Policy`.

  ## Keys

  A finding is identified per component: `purl|id` for every id it is known by
  (CVE, advisory id, aliases). A finding matches the baseline if any of its keys
  is in the snapshot, so a CVE seen under a different advisory id still matches.

  ## Resolved vs not observed

  A baseline key whose component was scanned this time and no longer matches is
  `resolved`. A key whose component was not scanned (failed, unsupported, skipped)
  is `not_observed`. The two are never merged: an unscanned component does not
  count as fixed.

  ## Scope

  The snapshot stores fingerprints of its scan configuration (lock file, model
  version, dev-dependency handling) and the scanned component set. A different
  configuration gives a warning and `scope_compatible: false`, so the delta is
  read with care.

  A baseline is only built from a complete scan. Any component not scanned
  rejects the build, because an incomplete snapshot would make later deltas lie.
  """

  alias Ravner.Policy
  alias Ravner.Vulns.Finding

  @model_version 1

  defstruct version: 1,
            generated_at: nil,
            lock_file: nil,
            lock_file_hash: nil,
            scope: %{},
            finding_keys: []

  @type t :: %__MODULE__{}

  @type component :: %{
          required(:ecosystem) => String.t(),
          required(:name) => String.t(),
          required(:version) => String.t(),
          required(:status) => String.t()
        }

  @type delta :: %{
          new: [Finding.t()],
          existing: [Finding.t()],
          resolved: [String.t()],
          not_observed: [String.t()]
        }

  # ── Build ──────────────────────────────────────────────────────────────────

  @doc """
  Builds a snapshot from a complete scan.

  Options: `:lock_file` (string), `:lock_file_hash` (string), `:skip_dev_deps`
  (boolean, default false), `:now` (DateTime, default now UTC).

  Returns `{:error, {:incomplete, names}}` when any component was not scanned.
  """
  @spec build([Finding.t()], [component()], keyword()) :: {:ok, t()} | {:error, term()}
  def build(findings, components, opts \\ []) do
    not_scanned = for c <- components, c.status != "scanned", do: purl(c)

    if not_scanned != [] do
      {:error, {:incomplete, Enum.sort(not_scanned)}}
    else
      lock_file = Keyword.get(opts, :lock_file)
      skip_dev = Keyword.get(opts, :skip_dev_deps, false)
      purls = components |> Enum.map(&purl/1) |> Enum.uniq() |> Enum.sort()

      keys =
        findings
        |> Enum.flat_map(&keys_for/1)
        |> Enum.uniq()
        |> Enum.sort()

      {:ok,
       %__MODULE__{
         version: 1,
         generated_at: Keyword.get(opts, :now, DateTime.utc_now(:second)),
         lock_file: lock_file,
         lock_file_hash: Keyword.get(opts, :lock_file_hash),
         scope: %{
           "resolution_model_version" => @model_version,
           "skip_dev_deps" => skip_dev,
           "scanned_purls" => purls,
           "config_fingerprint" => config_fingerprint(lock_file, skip_dev),
           "components_fingerprint" => digest(Enum.map(purls, &"purl=#{&1}\n")),
           "scope_fingerprint" =>
             digest([
               "lockfile=#{lock_file}\nmodel=#{@model_version}\n"
               | Enum.map(purls, &"purl=#{&1}\n")
             ])
         },
         finding_keys: keys
       }}
    end
  end

  # ── Scope comparison ───────────────────────────────────────────────────────

  @doc """
  Compares the current scan configuration with the snapshot's.

  Returns `{compatible?, warnings, added, removed}` where `added` and `removed`
  count components entering or leaving the scanned set.
  """
  @spec compare_scope(keyword(), t()) ::
          {boolean(), [String.t()], non_neg_integer(), non_neg_integer()}
  def compare_scope(current, %__MODULE__{} = baseline) do
    lock_file = Keyword.get(current, :lock_file)
    skip_dev = Keyword.get(current, :skip_dev_deps, false)
    current_components = Keyword.get(current, :scanned_purls, [])

    base_fp = baseline.scope["config_fingerprint"]
    base_lock = baseline.lock_file
    base_skip = baseline.scope["skip_dev_deps"]

    {compatible?, warnings} =
      if base_fp && base_fp != config_fingerprint(lock_file, skip_dev) do
        reasons =
          [
            base_lock && lock_file && base_lock != lock_file &&
              "lock file changed (#{base_lock} -> #{lock_file})",
            base_skip != skip_dev && "skip_dev_deps changed (#{base_skip} -> #{skip_dev})"
          ]
          |> Enum.filter(& &1)

        reasons = if reasons == [], do: ["scan configuration fingerprint changed"], else: reasons

        {false,
         [
           "Baseline scope configuration mismatch (#{Enum.join(reasons, ", ")}); delta comparison may not be directly comparable."
         ]}
      else
        {true, []}
      end

    base_set = MapSet.new(baseline.scope["scanned_purls"] || [])
    cur_set = MapSet.new(current_components)
    added = MapSet.size(MapSet.difference(cur_set, base_set))
    removed = MapSet.size(MapSet.difference(base_set, cur_set))

    warnings =
      if added > 0 or removed > 0,
        do:
          warnings ++
            ["Component set changed relative to baseline (#{added} added, #{removed} removed)."],
        else: warnings

    {compatible?, warnings, added, removed}
  end

  # ── Delta ──────────────────────────────────────────────────────────────────

  @doc """
  Classifies findings against the snapshot. `scanned_purls` is the set of
  components scanned in this run (list or `MapSet`). Scope changes are reported
  separately by `compare_scope/2`.
  """
  @spec delta([Finding.t()], [String.t()] | MapSet.t(), t() | nil) :: delta()
  def delta(findings, scanned_purls, baseline)

  def delta(findings, _scanned, nil) do
    %{new: findings, existing: [], resolved: [], not_observed: []}
  end

  def delta(findings, scanned_purls, %__MODULE__{} = baseline) do
    scanned = MapSet.new(scanned_purls)
    base_keys = MapSet.new(baseline.finding_keys)

    {existing, new, matched} =
      Enum.reduce(findings, {[], [], MapSet.new()}, fn f, {ex, nw, m} ->
        hits = Enum.filter(keys_for(f), &MapSet.member?(base_keys, &1))

        if hits == [],
          do: {ex, [f | nw], m},
          else: {[f | ex], nw, Enum.reduce(hits, m, &MapSet.put(&2, &1))}
      end)

    unmatched = Enum.reject(baseline.finding_keys, &MapSet.member?(matched, &1))

    {resolved, not_observed} =
      Enum.split_with(unmatched, fn key ->
        [purl | _] = String.split(key, "|", parts: 2)
        MapSet.member?(scanned, purl)
      end)

    %{
      new: Enum.reverse(new),
      existing: Enum.reverse(existing),
      resolved: Enum.sort(resolved),
      not_observed: Enum.sort(not_observed)
    }
  end

  @doc "Set of `Ravner.Policy.finding_key/1` values for new findings, for `Policy.evaluate/3`'s `:new` option."
  @spec new_keys(delta()) :: MapSet.t()
  def new_keys(%{new: new}), do: MapSet.new(new, &Policy.finding_key/1)

  # ── Persistence ────────────────────────────────────────────────────────────

  @doc "Encodes a snapshot as JSON."
  @spec encode(t()) :: String.t()
  def encode(%__MODULE__{} = b) do
    %{
      "version" => b.version,
      "generated_at" => b.generated_at && DateTime.to_iso8601(b.generated_at),
      "lock_file" => b.lock_file,
      "lock_file_hash" => b.lock_file_hash,
      "scope" => b.scope,
      "finding_keys" => b.finding_keys
    }
    |> Jason.encode!(pretty: true)
  end

  @doc "Decodes a snapshot from JSON. Rejects anything that is not a snapshot."
  @spec decode(String.t()) :: {:ok, t()} | {:error, term()}
  def decode(json) when is_binary(json) do
    with {:ok, map} when is_map(map) <- Jason.decode(json),
         {:ok, keys} when is_list(keys) <- Map.fetch(map, "finding_keys"),
         {:ok, scope} when is_map(scope) <- Map.fetch(map, "scope") do
      {:ok,
       %__MODULE__{
         version: map["version"] || 1,
         generated_at: parse_time(map["generated_at"]),
         lock_file: map["lock_file"],
         lock_file_hash: map["lock_file_hash"],
         scope: scope,
         finding_keys: keys
       }}
    else
      _ -> {:error, :invalid_baseline}
    end
  end

  defp parse_time(nil), do: nil

  defp parse_time(s) do
    case DateTime.from_iso8601(s) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  # ── Helpers ────────────────────────────────────────────────────────────────

  defp keys_for(%Finding{} = f) do
    purl = purl(%{ecosystem: f.ecosystem, name: f.package, version: f.version})

    [f.cve, f.id | f.aliases || []]
    |> Enum.reject(&(is_nil(&1) or &1 == ""))
    |> Enum.uniq()
    |> Enum.map(&"#{purl}|#{&1}")
  end

  defp purl(%{ecosystem: eco, name: name, version: ver}),
    do: "pkg:#{String.downcase(to_string(eco))}/#{name}@#{ver}"

  defp config_fingerprint(lock_file, skip_dev),
    do: digest(["lockfile=#{lock_file}\nmodel=#{@model_version}\nskip_dev_deps=#{skip_dev}\n"])

  defp digest(parts) do
    :sha256 |> :crypto.hash(parts) |> Base.encode16(case: :lower)
  end
end
