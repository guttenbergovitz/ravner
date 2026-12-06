defmodule Ravner.Scans.Scanners.LonkeroAdapter do
  @moduledoc """
  `Ravner.Scans.VulnerabilityScanner` adapter for the Lonkero security scanner CLI.
  """

  @behaviour Ravner.Scans.VulnerabilityScanner

  alias Ravner.SecurityScans
  alias Ravner.SystemCommand

  @default_timeout 180_000

  @impl true
  def name, do: "lonkero"

  @impl true
  def available?, do: System.find_executable("lonkero") != nil

  @impl true
  def scan(domain_name, opts \\ []) do
    timeout = Keyword.get(opts, :timeout, @default_timeout)
    temp_file = Path.join(System.tmp_dir!(), "lonkero_#{System.unique_integer([:positive])}.json")

    license_args =
      case Ravner.ApiKeys.get_effective_key("lonkero") do
        {_source, key, _} when is_binary(key) and key != "" ->
          ["-L", key]

        _ ->
          []
      end

    args =
      [
        "scan",
        domain_name,
        "-f",
        "json",
        "-o",
        temp_file,
        "--no-ml",
        "--concurrency",
        "10",
        "-q"
      ] ++ license_args

    case SystemCommand.run_with_timeout("lonkero", args, timeout) do
      {output, status} when is_integer(status) ->
        read_lonkero_output(temp_file, output, status)

      {:error, :timeout} ->
        File.rm(temp_file)
        {:error, "timed out after #{timeout}ms"}

      {:error, reason} ->
        File.rm(temp_file)
        {:error, reason}
    end
  end

  defp read_lonkero_output(temp_file, output, status) do
    case File.read(temp_file) do
      {:ok, content} ->
        File.rm(temp_file)
        {:ok, SecurityScans.parse_lonkero_output(content)}

      {:error, _} ->
        if status == 0 do
          {:ok, []}
        else
          {:error, "exited with code #{status}: #{String.slice(output, 0, 200)}"}
        end
    end
  end
end
