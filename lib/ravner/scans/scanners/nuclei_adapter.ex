defmodule Ravner.Scans.Scanners.NucleiAdapter do
  @moduledoc """
  `Ravner.Scans.VulnerabilityScanner` adapter for ProjectDiscovery Nuclei.
  """

  @behaviour Ravner.Scans.VulnerabilityScanner

  import Ecto.Query

  alias Ravner.Repo
  alias Ravner.SecurityScans
  alias Ravner.SystemCommand

  @default_timeout 180_000

  @nuclei_template_paths [
    "/app/.nuclei-templates",
    "/app/nuclei-templates",
    "/root/nuclei-templates"
  ]

  @tech_tag_rules [
    {["java", "spring", "springboot", "log4j"], ["spring", "springboot", "log4j", "java"]},
    {["wordpress", "wp", "wp-plugin"], ["wordpress", "wp-plugin"]},
    {["php", "laravel", "thinkphp"], ["php", "laravel", "thinkphp"]},
    {["nginx"], ["nginx", "http-header"]},
    {["apache", "httpd"], ["apache", "http-header"]},
    {["iis", "microsoft-iis"], ["iis", "http-header"]},
    {["cpanel", "whm"], ["cpanel"]},
    {["coldfusion"], ["coldfusion"]},
    {["django", "python"], ["django", "python"]},
    {["drupal"], ["drupal"]},
    {["joomla"], ["joomla"]},
    {["magento"], ["magento"]},
    {["rails", "ruby"], ["rails", "ruby"]},
    {["tomcat"], ["tomcat"]}
  ]

  @perf_flags [
    "-disable-update-check",
    "-no-stdin",
    "-c",
    "10",
    "-mhe",
    "10",
    "-bulk-size",
    "10",
    "-rl",
    "100",
    "-timeout",
    "3",
    "-retries",
    "0",
    "-no-interactsh"
  ]

  @impl true
  def name, do: "nuclei"

  @impl true
  def available?, do: System.find_executable("nuclei") != nil

  @impl true
  def scan(domain_name, opts \\ []) do
    domain_id = Keyword.fetch!(opts, :domain_id)
    config = Keyword.fetch!(opts, :config)
    httpx_metadata = Keyword.get(opts, :httpx_metadata, %{})
    timeout = Keyword.get(opts, :timeout, @default_timeout)

    detected_tech_strings = gather_detected_tech_strings(domain_id, httpx_metadata)

    tech_info =
      if detected_tech_strings != [], do: Enum.join(detected_tech_strings, ", "), else: "none"

    Ravner.ActivityLog.emit(:step, "Fingerprinted technologies: #{tech_info}")

    tech_tags = resolve_tech_tags(detected_tech_strings)
    {mode, final_tags} = select_nuclei_tags(tech_tags, config)
    log_tag_selection(mode, final_tags)

    args = build_args(domain_name, final_tags, config)

    case SystemCommand.run_with_timeout("nuclei", args, timeout) do
      {output, 0} ->
        {:ok, SecurityScans.parse_nuclei_output(output)}

      {:error, :timeout} ->
        {:error, "timed out after #{timeout}ms"}

      {:error, reason} ->
        {:error, reason}

      {output, code} ->
        {:error, "exited with code #{code}: #{String.slice(output, 0, 200)}"}
    end
  end

  @doc """
  Maps lowercased detected technology strings to Nuclei template tags.
  """
  @spec resolve_tech_tags([String.t()]) :: [String.t()]
  def resolve_tech_tags(detected_techs) when is_list(detected_techs) do
    @tech_tag_rules
    |> Enum.reduce([], fn {patterns, rule_tags}, acc ->
      if matches_any?(detected_techs, patterns), do: rule_tags ++ acc, else: acc
    end)
    |> Enum.uniq()
  end

  @doc """
  Selects Nuclei tag mode (`:profiled`, `:configured`, or `:generic`) and tags.
  """
  @spec select_nuclei_tags([String.t()], map()) ::
          {:profiled | :configured | :generic, [String.t()]}
  def select_nuclei_tags([_ | _] = tech_tags, _config), do: {:profiled, tech_tags}
  def select_nuclei_tags([], %{nuclei_tags: [_ | _] = tags}), do: {:configured, tags}
  def select_nuclei_tags([], _config), do: {:generic, ["cves", "misconfig", "exposure"]}

  defp gather_detected_tech_strings(domain_id, httpx_metadata) do
    probe_techs = Map.get(httpx_metadata, :tech_stack, [])
    server_header = Map.get(httpx_metadata, :server_header, "")

    db_metadata = Repo.get_by(Ravner.Domains.DomainMetadata, domain_id: domain_id)
    db_tech_stack = (db_metadata && db_metadata.tech_stack) || []
    db_server_header = (db_metadata && db_metadata.server_header) || ""

    db_tech_evidence =
      Repo.all(
        from(e in Ravner.Domains.TechEvidence,
          where: e.domain_id == ^domain_id,
          select: e.name
        )
      )

    (probe_techs ++ db_tech_stack ++ db_tech_evidence ++ [server_header, db_server_header])
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(&String.downcase/1)
    |> Enum.uniq()
  end

  defp log_tag_selection(:profiled, final_tags) do
    Ravner.ActivityLog.emit(
      :step,
      "Running profiled Nuclei scan with tags: #{Enum.join(final_tags, ", ")}"
    )
  end

  defp log_tag_selection(:configured, final_tags) do
    Ravner.ActivityLog.emit(
      :step,
      "Running Nuclei scan with configured tags: #{Enum.join(final_tags, ", ")}"
    )
  end

  defp log_tag_selection(:generic, final_tags) do
    Ravner.ActivityLog.emit(
      :step,
      "No specific technologies matched. Running generic scan with tags: #{Enum.join(final_tags, ", ")}"
    )
  end

  defp build_args(domain_name, final_tags, config) do
    severity_arg = Enum.join(config.nuclei_severities, ",")

    exclude_args =
      if config.nuclei_exclude_tags != [] do
        ["-etags", Enum.join(config.nuclei_exclude_tags, ",")]
      else
        []
      end

    [
      "-u",
      domain_name,
      "-severity",
      severity_arg,
      "-tags",
      Enum.join(final_tags, ","),
      "-jsonl",
      "-silent"
    ] ++
      exclude_args ++
      nuclei_template_flags() ++
      @perf_flags
  end

  defp matches_any?(list, patterns) do
    Enum.any?(list, fn item ->
      Enum.any?(patterns, &String.contains?(item, &1))
    end)
  end

  defp nuclei_template_flags do
    case Enum.find(@nuclei_template_paths, &File.dir?/1) do
      nil -> []
      path -> ["-t", path]
    end
  end
end
