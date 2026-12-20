defmodule Ravner.SystemCommand do
  @moduledoc """
  Runs external commands with timeout and process-group cleanup.
  """

  use Boundary, top_level?: true, deps: []

  @type result :: {String.t(), non_neg_integer()} | {:error, :timeout} | {:error, String.t()}

  # Variables a tool needs to run. The child is started with `env -i`, so everything else
  # from the BEAM environment (database URL, secret key base, API tokens) is not inherited.
  @allowed_env ~w(PATH HOME USER LOGNAME LANG TZ TMPDIR TERM)
  # A tool that writes more than this is stopped: its output is kept in memory until exit.
  @max_output_bytes 10 * 1024 * 1024

  @spec run_with_timeout(String.t(), [String.t()], non_neg_integer(), keyword()) :: result()
  def run_with_timeout(command, args, timeout, opts \\ [])
      when is_binary(command) and is_list(args) and is_integer(timeout) and timeout >= 0 do
    stdin = Keyword.get(opts, :stdin, :dev_null)
    env = Keyword.get(opts, :env, [])

    with {:ok, executable} <- find_executable(command),
         {:ok, {runner_path, runner_args_prefix}} <- find_setsid_runner() do
      shell_cmd = build_shell_command(executable, args, stdin, child_env(env))

      port_opts = [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: runner_args_prefix ++ ["/bin/bash", "-c", shell_cmd]
      ]

      port = Port.open({:spawn_executable, runner_path}, port_opts)

      os_pid =
        case Port.info(port, :os_pid) do
          {:os_pid, pid} -> pid
          _ -> nil
        end

      deadline = System.monotonic_time(:millisecond) + timeout

      case collect_port_output(port, deadline, "") do
        {:ok, output, status} ->
          {output, status}

        :timeout ->
          if os_pid, do: kill_process_group(os_pid)
          close_port(port)
          {:error, :timeout}

        :too_large ->
          if os_pid, do: kill_process_group(os_pid)
          close_port(port)
          {:error, "#{command} output exceeded #{@max_output_bytes} bytes"}
      end
    end
  end

  # Variables the child gets: the allowlisted ones from this process, then the caller's
  # explicit ones, which win.
  defp child_env(caller_env) do
    inherited =
      for name <- @allowed_env,
          value = System.get_env(name),
          value != nil,
          do: {name, value}

    inherited ++ Enum.map(caller_env, fn {k, v} -> {to_string(k), to_string(v)} end)
  end

  defp find_executable(command) do
    case System.find_executable(command) do
      nil ->
        if File.exists?(command) and not File.dir?(command) do
          {:ok, command}
        else
          {:error, "#{command} executable not found"}
        end

      executable ->
        {:ok, executable}
    end
  end

  defp find_setsid_runner do
    perl_script = "use POSIX qw(setsid); setsid(); exec @ARGV"

    cond do
      perl_path = System.find_executable("perl") ->
        {:ok, {perl_path, ["-e", perl_script, "--"]}}

      setsid_path = System.find_executable("setsid") ->
        {:ok, {setsid_path, []}}

      true ->
        {:error, "neither perl nor setsid executable found"}
    end
  end

  defp build_shell_command(executable, args, :dev_null, env) do
    "exec #{env_prefix(env)}#{escape_args([executable | args])} </dev/null"
  end

  defp build_shell_command(executable, args, :inherit, env) do
    "exec #{env_prefix(env)}#{escape_args([executable | args])}"
  end

  # `env -i` replaces the inherited environment, so only the listed variables reach the tool.
  defp env_prefix(env) do
    assignments = Enum.map_join(env, " ", fn {k, v} -> shell_escape("#{k}=#{v}") end)
    "env -i #{assignments} "
  end

  defp collect_port_output(port, deadline, acc) do
    remaining = max(deadline - System.monotonic_time(:millisecond), 0)

    receive do
      {^port, {:data, data}} ->
        if byte_size(acc) + byte_size(data) > @max_output_bytes do
          :too_large
        else
          collect_port_output(port, deadline, acc <> data)
        end

      {^port, {:exit_status, status}} ->
        {:ok, acc, status}
    after
      remaining ->
        :timeout
    end
  end

  defp close_port(port) do
    Port.close(port)
  rescue
    ArgumentError -> :ok
  end

  # Sends SIGTERM synchronously and schedules a SIGKILL escalation under
  # Task.Supervisor so the cleanup survives caller crashes and is properly
  # supervised. The grace period (500ms) allows the process to exit cleanly.
  defp kill_process_group(os_pid) do
    pgid_arg = "-#{os_pid}"
    _ = System.cmd("kill", ["-TERM", "--", pgid_arg], stderr_to_stdout: true)

    # Use Task.Supervisor to ensure SIGKILL fires even if caller crashes
    Task.Supervisor.start_child(
      Ravner.ScanTaskSupervisor,
      fn ->
        Process.sleep(500)
        _ = System.cmd("kill", ["-KILL", "--", pgid_arg], stderr_to_stdout: true)
      end,
      restart: :temporary
    )

    :ok
  end

  defp escape_args(args) do
    Enum.map_join(args, " ", &shell_escape/1)
  end

  defp shell_escape(arg) do
    arg = to_string(arg)

    if String.match?(arg, ~r/^[a-zA-Z0-9_.~+=@\/-]+$/) do
      arg
    else
      "'" <> String.replace(arg, "'", "'\"'\"'") <> "'"
    end
  end
end
