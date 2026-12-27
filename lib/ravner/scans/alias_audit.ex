defmodule Ravner.Scans.AliasAudit do
  @moduledoc """
  Whether a domain is a DNS alias (CNAME) of something that is gone.

  Somebody else may be able to register the missing name and publish under our domain. Only
  two things count as a sign: DNS says that the target does not exist, or a known hosting
  service answers that nobody uses the address. A lookup or request that fails is an error,
  never a finding and never "all fine".

  Not covered: addresses (A records) of released cloud servers, and delegated name servers.
  """

  alias Ravner.Scans
  alias Ravner.Scans.{BodyLimit, SameSiteRequest}

  @timeout 4_000
  @max_hops 8
  @max_body_bytes 16_384

  # Services where a customer picks the name, so a missing one can be taken by another customer.
  # Sources: Microsoft's guide on dangling DNS entries and the can-i-take-over-xyz list.
  @open_names ~w(azurewebsites.net cloudapp.net cloudapp.azure.com trafficmanager.net
                 blob.core.windows.net web.core.windows.net azureedge.net azure-api.net
                 azurecontainer.io elasticbeanstalk.com)

  # Services that answer for every name. What they say when nobody uses the address was checked
  # against each service in December 2026. The last two may ask a new customer for proof first.
  @unused_pages [
    {~r/(^|\.)s3[.-](.+\.)?amazonaws\.com$/, "Amazon S3", "The specified bucket does not exist",
     "high"},
    {~r/(^|\.)surge\.sh$/, "Surge", "project not found", "high"},
    {~r/\.github\.io$/, "GitHub Pages", "There isn't a GitHub Pages site here", "medium"},
    {~r/\.(herokuapp|herokudns)\.com$/, "Heroku", "No such app", "medium"}
  ]

  @spec audit(String.t()) :: {:ok, [map()]} | {:error, String.t()}
  def audit(domain_name) do
    case follow(domain_name, [], @max_hops) do
      {:ok, _exists?, []} -> {:ok, []}
      {:ok, false, targets} -> missing(domain_name, targets)
      {:ok, true, targets} -> unused(domain_name, targets)
      {:error, reason} -> {:error, "DNS lookup failed: #{inspect(reason)}"}
    end
  end

  @doc """
  The alias target of `name`, or `nil` when the name exists and is not an alias.
  `{:error, :nxdomain}` when the name does not exist.
  """
  @spec cname(String.t()) :: {:ok, String.t() | nil} | {:error, term()}
  def cname(name) do
    case :inet_res.resolve(String.to_charlist(name), :in, :cname, [], @timeout) do
      {:ok, message} ->
        {:ok,
         Enum.find_value(:inet_dns.msg(message, :anlist), fn answer ->
           if :inet_dns.rr(answer, :type) == :cname,
             do: answer |> :inet_dns.rr(:data) |> to_string()
         end)}

      {:error, reason} ->
        {:error, reason}
    end
  rescue
    error in [ArgumentError, ErlangError] -> {:error, Exception.message(error)}
  end

  # Walks the chain of aliases. Returns whether its last name exists, and the targets, last first.
  defp follow(_name, _targets, 0), do: {:error, :too_many_aliases}

  defp follow(name, targets, hops) do
    case resolver().cname(name) do
      {:ok, nil} -> {:ok, true, targets}
      {:ok, target} -> follow(normalize(target), [normalize(target) | targets], hops - 1)
      {:error, :nxdomain} -> {:ok, false, targets}
      {:error, reason} -> {:error, reason}
    end
  end

  defp missing(domain_name, [last | _] = targets) do
    cond do
      Enum.any?(@open_names, &String.ends_with?(last, "." <> &1)) ->
        {:ok,
         [
           finding(
             domain_name,
             targets,
             "high",
             "Alias of a cloud address that nobody uses",
             "#{last} does not exist any more. Another customer of the same service may be able to " <>
               "take this name and publish under #{domain_name}."
           )
         ]}

      free_to_register?(last) ->
        {:ok,
         [
           finding(
             domain_name,
             targets,
             "high",
             "Alias of a domain that is not registered",
             "#{Scans.root_domain(last)} does not exist. Whoever registers it controls what " <>
               "#{domain_name} shows."
           )
         ]}

      true ->
        {:ok,
         [
           finding(
             domain_name,
             targets,
             "low",
             "Alias of a name that does not exist",
             "#{last} does not exist, so #{domain_name} leads nowhere."
           )
         ]}
    end
  end

  # An internal name (corp.local) has no public top level and cannot be registered.
  defp free_to_register?(target) do
    root = Scans.root_domain(target)
    top = root |> String.split(".") |> List.last()

    resolver().cname(root) == {:error, :nxdomain} and match?({:ok, _}, resolver().cname(top))
  end

  defp unused(domain_name, targets) do
    services =
      Enum.filter(@unused_pages, fn {host, _, _, _} -> Enum.any?(targets, &(&1 =~ host)) end)

    case services do
      [] -> {:ok, []}
      [service | _] -> ask_service(domain_name, targets, service)
    end
  end

  # Plain http, because an unused address has no certificate for our domain.
  defp ask_service(domain_name, targets, {_host, service, phrase, severity}) do
    options =
      [
        receive_timeout: @timeout,
        connect_options: [timeout: @timeout],
        decode_body: false,
        into: BodyLimit.capped(@max_body_bytes)
      ]
      |> Keyword.merge(Application.get_env(:ravner, :alias_audit_req_opts, []))

    case SameSiteRequest.request(:get, "http://#{domain_name}/", options) do
      {:ok, %{status: 404, body: body}, _url} when is_binary(body) ->
        if String.contains?(String.downcase(body), String.downcase(phrase)),
          do: {:ok, [unused_finding(domain_name, targets, service, phrase, severity)]},
          else: {:ok, []}

      {:ok, _response, _url} ->
        {:ok, []}

      # Something is published there: it sends visitors to another site.
      {:error, {:external_redirect, _host}} ->
        {:ok, []}

      {:error, _reason} ->
        {:error, "#{service} did not answer"}
    end
  end

  defp unused_finding(domain_name, targets, service, phrase, severity) do
    domain_name
    |> finding(
      targets,
      severity,
      "Alias of an unused #{service} address",
      "#{service} says that nobody uses this address. Another customer may be able to take it " <>
        "and publish under #{domain_name}."
    )
    |> update_in([:detail, "evidence"], &"#{&1}\n#{service} answers: #{phrase}")
  end

  defp finding(domain_name, targets, severity, title, description) do
    chain = Enum.join([domain_name | Enum.reverse(targets)], " → ")

    %{
      severity: severity,
      title: title,
      target: domain_name,
      detail: %{
        "source" => "alias_audit",
        "description" =>
          description <>
            " Remove the CNAME record if the address is no longer needed, or set the service up again.",
        "evidence" => chain
      }
    }
  end

  defp normalize(name), do: name |> String.trim_trailing(".") |> String.downcase()

  defp resolver, do: Application.get_env(:ravner, :alias_resolver, __MODULE__)
end
