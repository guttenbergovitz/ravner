defmodule Ravner.Scans.CveLookup do
  @moduledoc """
  Surface-level CVE analysis: maps detected technologies (Wappalyzer evidence
  with versions) to known vulnerabilities via the OSV.dev batch API.

  Only technologies that map to a package ecosystem (npm, PyPI, …) are
  queried — unmapped techs are skipped to avoid keyword-search noise. One
  batched request per scan keeps this cheap; no caching layer for now.
  """

  require Logger

  import Ecto.Query

  alias Ravner.Repo
  alias Ravner.Scans.HttpRetry

  @osv_batch_url "https://api.osv.dev/v1/querybatch"
  @receive_timeout 15_000
  @max_retries 2

  alias Ravner.Scans.CveCache

  # Comprehensive technology → {OSV ecosystem, package} mapping.
  # Covers modern frontend frameworks, backend runtimes, CMSs, and web servers.
  @ecosystem_map %{
    # JavaScript / TypeScript frameworks & libraries
    "next.js" => {"npm", "next"},
    "nextjs" => {"npm", "next"},
    "astro" => {"npm", "astro"},
    "payload" => {"npm", "payload"},
    "payload cms" => {"npm", "payload"},
    "vue.js" => {"npm", "vue"},
    "vue" => {"npm", "vue"},
    "nuxt.js" => {"npm", "nuxt"},
    "nuxt" => {"npm", "nuxt"},
    "svelte" => {"npm", "svelte"},
    "sveltekit" => {"npm", "@sveltejs/kit"},
    "@sveltejs/kit" => {"npm", "@sveltejs/kit"},
    "remix" => {"npm", "@remix-run/react"},
    "strapi" => {"npm", "@strapi/strapi"},
    "gatsby" => {"npm", "gatsby"},
    "react" => {"npm", "react"},
    "angular" => {"npm", "@angular/core"},
    "angularjs" => {"npm", "angular"},
    "jquery" => {"npm", "jquery"},
    "bootstrap" => {"npm", "bootstrap"},
    "lodash" => {"npm", "lodash"},
    "moment.js" => {"npm", "moment"},
    "axios" => {"npm", "axios"},
    "express" => {"npm", "express"},
    "tailwindcss" => {"npm", "tailwindcss"},

    # Python
    "django" => {"PyPI", "django"},
    "fastapi" => {"PyPI", "fastapi"},
    "flask" => {"PyPI", "flask"},

    # PHP & CMS
    "php" => {"Bitnami", "php"},
    "laravel" => {"Packagist", "laravel/framework"},
    "symfony" => {"Packagist", "symfony/symfony"},
    "drupal" => {"Packagist", "drupal/core"},
    "wordpress" => {"Bitnami", "wordpress"},

    # Web servers & infrastructure
    "apache" => {"Debian", "apache2"},
    "apache http server" => {"Debian", "apache2"},
    "nginx" => {"Debian", "nginx"},

    # Other runtimes
    "rails" => {"RubyGems", "rails"},
    "ruby on rails" => {"RubyGems", "rails"},
    "phoenix" => {"Hex", "phoenix"}
  }

  @doc """
  Returns the ecosystem mapping.
  """
  def ecosystem_map, do: @ecosystem_map

  @doc """
  Returns CVE findings for a domain based on its stored tech evidence.

  Disabled feature and no mappable evidence yield `{:ok, []}`. External source
  failures are returned so callers do not record a false clean result.

  Use `lookup_with_coverage/2` when the caller needs to know what was checked.
  """
  @spec lookup(integer(), String.t()) :: {:ok, [map()]} | {:error, term()}
  def lookup(domain_id, domain_name) do
    case lookup_with_coverage(domain_id, domain_name) do
      {:ok, findings, _phase} -> {:ok, findings}
      {:error, reason, _phase} -> {:error, reason}
    end
  end

  @doc """
  Like `lookup/2`, plus the CVE phase record for `Ravner.Scans.Coverage`:

      %{"status" => "ok" | "unverified" | "skipped" | "error",
        "checked" => n, "unmeasured" => [%{"name" => _, "reason" => _}], "reason" => _}

    * `ok` — at least one technology was checked against OSV.
    * `unverified` — nothing checkable: no technologies, or none with a usable version
      and a mapped ecosystem. The empty findings list is not a clean result.
    * `skipped` — the feature is disabled by configuration.
    * `error` — OSV or the database failed.
  """
  @spec lookup_with_coverage(integer(), String.t()) ::
          {:ok, [map()], map()} | {:error, term(), map()}
  def lookup_with_coverage(domain_id, domain_name) do
    if enabled?() do
      do_lookup(domain_id, domain_name)
    else
      {:ok, [], phase("skipped", 0, [], "CVE lookup disabled by configuration")}
    end
  rescue
    e in [
      DBConnection.ConnectionError,
      Postgrex.Error,
      Req.TransportError,
      Mint.TransportError,
      RuntimeError
    ] ->
      Logger.warning("CVE lookup failed for #{domain_name}: #{inspect(e)}")
      reason = {:lookup_failed, Exception.message(e)}
      {:error, reason, phase("error", 0, [], inspect(reason))}
  end

  defp do_lookup(domain_id, domain_name) do
    rows =
      Ravner.Domains.TechEvidence
      |> where([e], e.domain_id == ^domain_id)
      |> select([e], {e.name, e.version, e.confidence, e.source})
      |> Repo.all()

    {queries, unmeasured} = classify(rows)

    case queries do
      [] ->
        reason =
          if rows == [],
            do: "no technologies detected",
            else: "no technology with a usable version and a known OSV ecosystem"

        {:ok, [], phase("unverified", 0, unmeasured, reason)}

      _ ->
        case CveCache.fetch_batch(queries, &fetch_osv/1) do
          {:error, reason} ->
            {:error, reason, phase("error", 0, unmeasured, inspect(reason))}

          vulns_by_key ->
            findings =
              Enum.flat_map(queries, fn {name, version, ecosystem, _pkg} ->
                vulns_by_key
                |> Map.get({name, version}, [])
                |> Enum.filter(&actionable_vuln?/1)
                |> Enum.map(&finding_for(&1, name, version, domain_name, ecosystem))
              end)

            {:ok, findings, phase("ok", length(queries), unmeasured, nil)}
        end
    end
  end

  # Splits evidence rows into checkable `{name, version, ecosystem, package}` queries
  # and the rows that could not be checked, each with the reason.
  defp classify(rows) do
    {queries, unmeasured} =
      Enum.reduce(rows, {[], []}, fn {name, version, confidence, source}, {qs, um} ->
        cond do
          implied_source?(source) or (not is_nil(confidence) and confidence < 70) ->
            {qs, [%{"name" => name, "reason" => "low confidence or implied"} | um]}

          not (is_binary(version) and version != "" and valid_version?(version)) ->
            {qs, [%{"name" => name, "reason" => "no usable version"} | um]}

          true ->
            case Map.get(@ecosystem_map, String.downcase(name)) do
              nil ->
                {qs, [%{"name" => name, "reason" => "no known OSV ecosystem"} | um]}

              {ecosystem, package} ->
                {[{name, version, ecosystem, package} | qs], um}
            end
        end
      end)

    {Enum.uniq(queries), Enum.reverse(unmeasured)}
  end

  defp implied_source?(source), do: is_binary(source) and String.contains?(source, "implied")

  defp phase(status, checked, unmeasured, reason) do
    base = %{"status" => status, "checked" => checked, "unmeasured" => unmeasured}
    if reason, do: Map.put(base, "reason", reason), else: base
  end

  @doc """
  Returns true if the version string is valid, non-empty, and starts with a version digit.
  """
  @spec valid_version?(term()) :: boolean()
  def valid_version?(version) when is_binary(version) do
    trimmed = String.trim(version)
    trimmed != "" and Regex.match?(~r/^\d+(\.\d+)*/, trimmed)
  end

  def valid_version?(_), do: false

  @doc false
  def actionable_vuln?(_vuln), do: true

  # ─── OSV ─────────────────────────────────────────────────────────────────

  @doc false
  def fetch_osv(queries) do
    body = %{
      queries:
        Enum.map(queries, fn {_name, version, ecosystem, package} ->
          %{"package" => %{"name" => package, "ecosystem" => ecosystem}, "version" => version}
        end)
    }

    req_opts =
      [url: @osv_batch_url, json: body, receive_timeout: @receive_timeout, retry: false]
      |> Keyword.merge(Application.get_env(:ravner, :cve_lookup_req_opts, []))

    result =
      HttpRetry.with_retry(
        fn -> Req.post(req_opts) end,
        max_retries: @max_retries
      )

    case result do
      {:ok, %Req.Response{status: 200, body: %{"results" => results}}} ->
        queries
        |> Enum.zip(results)
        |> Map.new(fn {{name, version, _, _}, result} ->
          raw_vulns = List.wrap(result["vulns"])
          hydrated_vulns = hydrate_vulns(raw_vulns)
          {{name, version}, hydrated_vulns}
        end)

      other ->
        Logger.warning("OSV querybatch failed: #{inspect(other)}")
        {:error, {:osv_unavailable, other}}
    end
  end

  defp hydrate_vulns(vulns) do
    vulns
    |> Enum.take(25)
    |> Task.async_stream(&hydrate_single_vuln/1,
      max_concurrency: 5,
      timeout: 3_000,
      on_timeout: :kill_task
    )
    |> Enum.map(fn
      {:ok, v} -> v
      _ -> %{}
    end)
    |> Enum.reject(&(&1 == %{}))
  end

  defp hydrate_single_vuln(%{"id" => id} = vuln) do
    if (vuln["summary"] && vuln["summary"] != "") ||
         (vuln["details"] && vuln["details"] != "") ||
         (is_list(vuln["aliases"]) and vuln["aliases"] != []) do
      vuln
    else
      url = "https://api.osv.dev/v1/vulns/#{id}"

      req_opts =
        [url: url, receive_timeout: 3_000, retry: false]
        |> Keyword.merge(Application.get_env(:ravner, :cve_lookup_req_opts, []))

      case Req.get(req_opts) do
        {:ok, %Req.Response{status: 200, body: full}} when is_map(full) ->
          Map.merge(vuln, full)

        _ ->
          vuln
      end
    end
  rescue
    _e in [Req.TransportError, Mint.TransportError, RuntimeError] -> vuln
  end

  # ─── Finding shape ───────────────────────────────────────────────────────

  defp finding_for(vuln, tech, version, domain_name, ecosystem) do
    id = vuln["id"] || "unknown"
    cve_id = canonical_cve_id(vuln, id)
    summary = extract_vuln_summary(vuln, tech)

    cvss_severity =
      get_in(vuln, ["database_specific", "severity"]) ||
        extract_cvss_severity(vuln)

    display_tech =
      if version && String.trim(version) != "", do: "#{tech} v#{version}", else: tech

    raw_refs = extract_raw_refs(vuln)

    direct_refs =
      [
        if(String.starts_with?(cve_id, "CVE-"),
          do: "https://nvd.nist.gov/vuln/detail/#{cve_id}"
        ),
        "https://osv.dev/vulnerability/#{id}"
      ]
      |> Enum.reject(&is_nil/1)

    all_refs = Enum.uniq(direct_refs ++ raw_refs) |> Enum.take(8)

    all_aliases =
      [id | vuln["aliases"] || []]
      |> Enum.reject(&(&1 == cve_id))
      |> Enum.uniq()

    distro_mapped? = ecosystem in ["Debian", "Bitnami"]
    confidence = if distro_mapped?, do: "low", else: "medium"

    advisory_note =
      if distro_mapped? do
        "Matched via #{ecosystem} ecosystem from HTTP fingerprint. OS package backports may already patch this version; verify against lockfile or server package manager."
      else
        nil
      end

    %{
      severity: map_severity(cvss_severity),
      title: "#{cve_id} — #{display_tech}: #{summary}",
      target: domain_name,
      detail: %{
        "cve" => cve_id,
        "osv_id" => id,
        "tech" => tech,
        "version" => version,
        "ecosystem" => ecosystem,
        "confidence" => confidence,
        "advisory_note" => advisory_note,
        "summary" => summary,
        "description" => vuln["details"],
        "aliases" => all_aliases,
        "references" => all_refs,
        "source" => "osv.dev"
      }
    }
  end

  @doc false
  def extract_cvss_severity(vuln) do
    scores =
      for aff <- List.wrap(vuln["affected"]),
          sev <- List.wrap(aff["severity"]),
          score = sev["score"],
          is_binary(score) do
        score
      end

    case scores do
      [score | _] ->
        cond do
          String.contains?(score, "AV:N/AC:L") and String.contains?(score, "C:H/I:H/A:H") ->
            "critical"

          String.contains?(score, "C:H") or String.contains?(score, "I:H") ->
            "high"

          true ->
            "medium"
        end

      _ ->
        "medium"
    end
  end

  @doc false
  def map_severity(sev) when is_binary(sev) do
    case String.downcase(sev) do
      s when s in ["critical", "high", "medium", "low"] -> s
      _ -> "medium"
    end
  end

  @doc false
  def map_severity(_), do: "medium"

  defp canonical_cve_id(vuln, id) do
    Enum.find(vuln["aliases"] || [], &String.starts_with?(&1, "CVE-")) ||
      case Regex.run(~r/(\d{4}-\d+)/, id) do
        [_, num] -> "CVE-#{num}"
        _ -> id
      end
  end

  defp extract_vuln_summary(vuln, tech) do
    cond do
      vuln["summary"] && vuln["summary"] != "" ->
        vuln["summary"]

      vuln["details"] && vuln["details"] != "" ->
        vuln["details"] |> String.split("\n") |> hd() |> String.slice(0, 140)

      true ->
        "Security vulnerability affecting #{tech}"
    end
  end

  defp extract_raw_refs(vuln) do
    vuln
    |> Map.get("references", [])
    |> Enum.map(fn
      %{"url" => url} -> url
      url when is_binary(url) -> url
      _ -> nil
    end)
    |> Enum.reject(&is_nil/1)
  end

  defp enabled?, do: Application.get_env(:ravner, :cve_lookup_enabled, true)
end
