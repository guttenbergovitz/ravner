defmodule Ravner.Scans.MailAudit do
  @moduledoc """
  Whether e-mail can be sent in a domain's name: its SPF record and DMARC policy.
  A lookup that fails is an error, never "no record".
  """

  @timeout 4_000

  @spec audit(String.t()) :: {:ok, [map()]} | {:error, String.t()}
  def audit(domain_name) do
    resolver = Application.get_env(:ravner, :mail_txt_resolver, __MODULE__)

    with {:ok, records} <- resolver.txt(domain_name),
         {:ok, dmarc} <- dmarc_records(resolver, domain_name) do
      {:ok, spf_findings(domain_name, records) ++ dmarc_findings(domain_name, dmarc)}
    else
      {:error, reason} -> {:error, "DNS lookup failed: #{inspect(reason)}"}
    end
  end

  @doc "TXT records of `name`. `{:error, :nxdomain}` when the name does not exist."
  @spec txt(String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def txt(name) do
    case :inet_res.resolve(String.to_charlist(name), :in, :txt, [], @timeout) do
      {:ok, message} ->
        {:ok,
         for(
           answer <- :inet_dns.msg(message, :anlist),
           :inet_dns.rr(answer, :type) == :txt,
           do: answer |> :inet_dns.rr(:data) |> IO.iodata_to_binary()
         )}

      {:error, reason} ->
        {:error, reason}
    end
  rescue
    error in [ArgumentError, ErlangError] -> {:error, Exception.message(error)}
  end

  # No _dmarc name means no policy. A missing domain itself is an error above.
  defp dmarc_records(resolver, domain_name) do
    case resolver.txt("_dmarc." <> domain_name) do
      {:error, :nxdomain} -> {:ok, []}
      other -> other
    end
  end

  defp spf_findings(domain, records) do
    case Enum.filter(records, &(String.downcase(&1) =~ ~r/^v=spf1(\s|$)/)) do
      [] ->
        [finding(domain, "spf", "medium", "No SPF record", nil)]

      [record] ->
        spf_policy(domain, record)

      [record | _] ->
        [finding(domain, "spf", "medium", "More than one SPF record", record)]
    end
  end

  defp spf_policy(domain, record) do
    terms = record |> String.downcase() |> String.split()

    cond do
      "+all" in terms or "all" in terms ->
        [finding(domain, "spf", "high", "SPF allows any server to send", record)]

      "-all" in terms or "~all" in terms or Enum.any?(terms, &(&1 =~ ~r/^redirect=/)) ->
        []

      true ->
        [finding(domain, "spf", "low", "SPF does not reject unauthorised senders", record)]
    end
  end

  defp dmarc_findings(domain, records) do
    case Enum.find(records, &(String.downcase(&1) =~ ~r/^v=dmarc1\b/)) do
      nil ->
        [finding(domain, "dmarc", "medium", "No DMARC policy", nil)]

      record ->
        if String.downcase(record) =~ ~r/;\s*p\s*=\s*(reject|quarantine)\b/,
          do: [],
          else: [finding(domain, "dmarc", "low", "DMARC only monitors", record)]
    end
  end

  defp finding(domain, check, severity, title, record) do
    %{
      severity: severity,
      title: title,
      target: domain,
      detail: %{"source" => "mail_audit", "check" => check, "record" => record}
    }
  end
end
