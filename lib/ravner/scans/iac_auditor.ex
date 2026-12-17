defmodule Ravner.Scans.IacAuditor do
  @moduledoc """
  Audits container and CI definitions for security misconfigurations.

  Port of angry-turnip `internal/container`. Works on file contents, so it runs on
  whatever a repository provider returned, with no filesystem access.

  ## Rules

    * `DOCKER-001` (high): the final stage has no `USER`, or runs as root/0.
    * `DOCKER-002` (medium): base image has no tag, or uses `:latest`.
    * `DOCKER-003` (high): `ENV` sets a secret-looking key to a literal value.
    * `DOCKER-004` (low): base image is a build argument, so it cannot be verified.
    * `GHA-001` (medium): action pinned to a mutable ref instead of a 40-char SHA.
    * `GHA-002` (high): `pull_request_target` trigger.
    * `BITBUCKET-001` (medium): pipeline image has no tag, or uses `:latest`.
    * `BITBUCKET-002` (medium): `pipe:` has no version, or uses `:latest`.

  ## Differences from angry-turnip

  Fixed where atnp is wrong:
    * `FROM localhost:5000/app` is treated as unpinned (atnp read the registry
      port as a tag). `FROM scratch` is not flagged.
    * `DOCKER-001` looks at the final stage only. atnp accepted a `USER` in a
      build stage.
    * Continuation lines (`\\`) are joined, so a multi-line `ENV` is seen.
    * `DOCKER-003` matches the key name, not the whole line, so `ENV APP=x`
      with `TOKEN` in a value no longer triggers.

  Extended: Dockerfile variants (`Dockerfile.prod`, `Containerfile`) and
  workflows at any depth, not only the repo root.
  """

  @type issue :: %{
          file_path: String.t(),
          line_number: non_neg_integer(),
          rule_id: String.t(),
          title: String.t(),
          message: String.t(),
          severity: String.t()
        }

  @secret_key ~r/(SECRET|PASSWORD|PASSWD|TOKEN|API_?KEY|PRIVATE_KEY)/i
  @action_ref ~r/uses:\s*([A-Za-z0-9_\-\.\/]+)@([A-Za-z0-9_\-\.]+)/
  @sha ~r/\A[0-9a-f]{40}\z/

  @doc "True when a path holds a Dockerfile, Containerfile, or GitHub workflow."
  @spec auditable?(String.t()) :: boolean()
  def auditable?(path) do
    base = Path.basename(path)

    doc? = String.ends_with?(base, [".md", ".txt", ".rst", ".adoc"])

    dockerfile? =
      not doc? and
        (base == "Dockerfile" or String.starts_with?(base, "Dockerfile.") or
           base == "Containerfile")

    workflow? =
      String.contains?(path, ".github/workflows/") and String.ends_with?(path, [".yml", ".yaml"])

    dockerfile? or workflow? or pipelines?(path)
  end

  @doc """
  Audits every auditable file in a `%{path => content}` map. Results are sorted
  by path, then line.
  """
  @spec audit_files(%{String.t() => String.t()}) :: [issue()]
  def audit_files(files) when is_map(files) do
    files
    |> Enum.filter(fn {path, _} -> auditable?(path) end)
    |> Enum.sort_by(fn {path, _} -> path end)
    |> Enum.flat_map(fn {path, content} -> audit(path, content) end)
  end

  @doc "Audits one file by path and content."
  @spec audit(String.t(), String.t()) :: [issue()]
  def audit(path, content) when is_binary(content) do
    cond do
      dockerfile?(path) -> audit_dockerfile(path, content)
      workflow?(path) -> audit_workflow(path, content)
      pipelines?(path) -> audit_pipelines(path, content)
      true -> []
    end
  end

  defp dockerfile?(path),
    do: auditable?(path) and not workflow?(path) and not pipelines?(path)

  # Bitbucket Pipelines config lives at the repository root only.
  defp pipelines?(path),
    do: path in ["bitbucket-pipelines.yml", "bitbucket-pipelines.yaml"]

  defp workflow?(path),
    do:
      String.contains?(path, ".github/workflows/") and String.ends_with?(path, [".yml", ".yaml"])

  # ── Dockerfile ─────────────────────────────────────────────────────────────

  defp audit_dockerfile(path, content) do
    instructions = logical_instructions(content)

    {issues, final_user} =
      Enum.reduce(instructions, {[], nil}, fn {line_no, text}, {acc, user} ->
        [keyword | rest] = String.split(text, ~r/\s+/, parts: 2)
        arg = List.first(rest) || ""

        case String.upcase(keyword) do
          "FROM" ->
            {acc ++ check_from(path, line_no, arg), nil}

          "USER" ->
            {acc, String.trim(arg)}

          "ENV" ->
            {acc ++ check_env(path, line_no, arg), user}

          _ ->
            {acc, user}
        end
      end)

    if final_user in [nil, "root", "0", "0:0", "root:root"] do
      issues ++
        [
          issue(
            path,
            1,
            "DOCKER-001",
            "Container Running as Root",
            "The final stage has no non-root USER instruction (#{final_user || "none"}).",
            "high"
          )
        ]
    else
      issues
    end
  end

  defp check_from(path, line_no, arg) do
    tokens = arg |> String.split() |> Enum.reject(&String.starts_with?(&1, "--"))
    image = List.first(tokens) || ""

    cond do
      image == "" or String.downcase(image) == "scratch" ->
        []

      String.contains?(image, "$") ->
        [
          issue(
            path,
            line_no,
            "DOCKER-004",
            "Base Image Uses Build Argument",
            "Base image #{inspect(image)} is set by a build argument and cannot be checked statically.",
            "low"
          )
        ]

      pinned?(image) ->
        []

      true ->
        [
          issue(
            path,
            line_no,
            "DOCKER-002",
            "Unpinned Docker Base Image Tag",
            "Base image #{inspect(image)} has no tag or uses :latest. Pin to a version tag or digest.",
            "medium"
          )
        ]
    end
  end

  # A digest pins the image. Otherwise the tag is whatever follows the last ":" that
  # comes after the last "/", so a registry port (localhost:5000/app) is not a tag.
  defp pinned?(image) do
    cond do
      String.contains?(image, "@sha256:") ->
        true

      true ->
        last_segment = image |> String.split("/") |> List.last()

        case String.split(last_segment, ":", parts: 2) do
          [_name, tag] when tag not in ["", "latest"] -> true
          _ -> false
        end
    end
  end

  defp check_env(path, line_no, arg) do
    arg
    |> env_pairs()
    |> Enum.flat_map(fn {key, value} ->
      if Regex.match?(@secret_key, key) and value != "" and not String.starts_with?(value, "$") do
        [
          issue(
            path,
            line_no,
            "DOCKER-003",
            "Sensitive Data in ENV Instruction",
            "ENV #{key} sets a secret-looking value. Secrets in ENV persist in image metadata. Use a build secret or runtime injection.",
            "high"
          )
        ]
      else
        []
      end
    end)
  end

  # `ENV KEY=VALUE KEY2="v 2"` and the legacy `ENV KEY VALUE` form.
  defp env_pairs(arg) do
    if String.contains?(arg, "=") do
      Regex.scan(~r/([A-Za-z_][A-Za-z0-9_]*)=("[^"]*"|'[^']*'|\S*)/, arg)
      |> Enum.map(fn [_, k, v] -> {k, String.trim(v, ~s(")) |> String.trim(~s('))} end)
    else
      case String.split(arg, ~r/\s+/, parts: 2) do
        [key, value] -> [{key, value}]
        [key] -> [{key, ""}]
      end
    end
  end

  # Joins `\` continuation lines. Each logical instruction keeps the number of its first line.
  defp logical_instructions(content) do
    content
    |> String.split(["\r\n", "\n"])
    |> Enum.with_index(1)
    |> Enum.reduce({[], nil}, fn {raw, n}, {acc, pending} ->
      line = String.trim(raw)

      cond do
        pending == nil and (line == "" or String.starts_with?(line, "#")) ->
          {acc, nil}

        pending != nil and String.starts_with?(line, "#") ->
          {acc, pending}

        true ->
          {start, text} = if pending, do: pending, else: {n, ""}
          joined = String.trim(text <> " " <> line)

          if String.ends_with?(line, "\\") do
            {acc, {start, String.trim_trailing(joined, "\\") |> String.trim()}}
          else
            {[{start, joined} | acc], nil}
          end
      end
    end)
    |> then(fn {acc, pending} ->
      final = if pending, do: [pending], else: []
      Enum.reverse(final ++ acc)
    end)
  end

  # ── GitHub Actions ─────────────────────────────────────────────────────────

  @pipe ~r/pipe:\s*["']?([A-Za-z0-9_\-\.]+\/[A-Za-z0-9_\-\.]+)(?::([^\s"']+))?/
  @pipeline_image ~r/^\s*(?:-\s*)?image:\s*["']?([^\s"']+)/

  defp audit_pipelines(path, content) do
    content
    |> String.split(["\r\n", "\n"])
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {raw, n} ->
      line = raw |> String.trim() |> strip_comment()

      cond do
        line == "" ->
          []

        match = Regex.run(@pipe, line) ->
          pipe = Enum.at(match, 1)
          version = Enum.at(match, 2)

          if pinned_version?(version) do
            []
          else
            [
              issue(
                path,
                n,
                "BITBUCKET-002",
                "Unpinned Pipeline Pipe",
                "Pipe #{inspect(pipe)} has no version or uses latest. Pin it to a released version.",
                "medium"
              )
            ]
          end

        match = Regex.run(@pipeline_image, line) ->
          [_, image] = match

          if pinned_image?(image) do
            []
          else
            [
              issue(
                path,
                n,
                "BITBUCKET-001",
                "Unpinned Pipeline Image",
                "Image #{inspect(image)} has no tag or uses latest. Pin it to a tag or digest.",
                "medium"
              )
            ]
          end

        true ->
          []
      end
    end)
  end

  # An image is pinned when it has a digest, or a tag other than latest. A port-only
  # registry host (registry:5000/app) has no tag, so the tag is read after the last slash.
  defp pinned_image?(image) do
    if String.contains?(image, "@") do
      true
    else
      last = image |> String.split("/") |> List.last()

      case String.split(last, ":", parts: 2) do
        [_, tag] -> pinned_version?(tag)
        _ -> false
      end
    end
  end

  defp pinned_version?(version), do: is_binary(version) and version not in ["", "latest"]

  defp audit_workflow(path, content) do
    content
    |> String.split(["\r\n", "\n"])
    |> Enum.with_index(1)
    |> Enum.flat_map(fn {raw, n} ->
      line = raw |> String.trim() |> strip_comment()

      cond do
        line == "" ->
          []

        String.contains?(line, "pull_request_target") ->
          [
            issue(
              path,
              n,
              "GHA-002",
              "Insecure pull_request_target Trigger",
              "pull_request_target runs with write permissions and secret access for untrusted PRs. Do not check out or execute PR code in it.",
              "high"
            )
          ]

        match = Regex.run(@action_ref, line) ->
          [_, action, ref] = match

          if local_or_docker?(action) or Regex.match?(@sha, ref) do
            []
          else
            [
              issue(
                path,
                n,
                "GHA-001",
                "Unpinned GitHub Action Tag",
                "Action #{inspect(action <> "@" <> ref)} uses a mutable ref. Pin to a 40-character commit SHA.",
                "medium"
              )
            ]
          end

        true ->
          []
      end
    end)
  end

  defp local_or_docker?(action), do: String.starts_with?(action, ["./", "docker://"])

  # Whole-line comments and trailing " # ..." comments. `#` inside a value
  # (no leading space) is kept.
  defp strip_comment("#" <> _), do: ""

  defp strip_comment(line) do
    case String.split(line, " #", parts: 2) do
      [code, _] -> String.trim(code)
      [code] -> code
    end
  end

  defp issue(path, line, rule, title, message, severity) do
    %{
      file_path: path,
      line_number: line,
      rule_id: rule,
      title: title,
      message: message,
      severity: severity
    }
  end
end
