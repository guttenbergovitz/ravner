defmodule RavnerWeb.DomainLive.RepoScanMessage do
  @moduledoc """
  Flash wording for repository scans.

  The wording follows the scan status the scanner recorded. A failed, incomplete or
  unverified scan never reads as clean, even when it found no vulnerabilities.
  """

  @type level :: :info | :warning | :error

  @doc """
  Level and message for one or more repository scan results. Each result is
  `%{repository: repo, vulnerabilities: list}` or `%{repository: repo, error: reason}`.
  """
  @spec for_results([map()]) :: {level(), String.t()}
  def for_results([]), do: {:warning, "No repository was scanned."}

  def for_results(results) do
    statuses = Enum.map(results, &status/1)
    vulns = results |> Enum.map(&vulnerability_count/1) |> Enum.sum()
    total = length(results)

    cond do
      Enum.all?(statuses, &(&1 == "clean")) ->
        {:info, "Repository scan completed — 0 dependency vulnerabilities found (Clean)."}

      Enum.any?(statuses, &(&1 == "error")) ->
        failed = Enum.count(statuses, &(&1 == "error"))

        {:error, "#{failed} of #{total} repository scans failed. Their results are not complete."}

      Enum.any?(statuses, &(&1 in ["unverified", "incomplete"])) ->
        {:warning,
         "Repository scan completed with gaps: #{vulns} known vulnerabilities, " <>
           "but the scan is not complete. Not clean."}

      true ->
        {:warning, "Repository scan completed — #{vulns} dependency vulnerabilities found."}
    end
  end

  defp status(%{error: _}), do: "error"

  defp status(%{repository: %{scan_status: "scanned"}} = result),
    do: if(vulnerability_count(result) == 0, do: "clean", else: "vulnerable")

  defp status(%{repository: %{scan_status: status}}) when is_binary(status), do: status
  defp status(_), do: "unknown"

  defp vulnerability_count(%{vulnerabilities: list}) when is_list(list), do: length(list)
  defp vulnerability_count(_), do: 0
end
