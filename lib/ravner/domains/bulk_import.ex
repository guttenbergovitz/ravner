defmodule Ravner.Domains.BulkImport do
  @moduledoc """
  Sub-context for parsing, classifying, deduplicating, and bulk-importing apex
  domains from newline-separated text inputs.

  Delegated from `Ravner.Domains`.
  """

  import Ecto.Query

  alias Ravner.ChangesetErrors
  alias Ravner.Domains
  alias Ravner.Domains.Domain
  alias Ravner.Repo

  # Known multi-part ccTLD second-level domains (e.g. .co.uk, .com.ua).
  # Kept as a sorted list (no duplicates) for easy auditing.
  @multi_part_tlds ~w(
    co.hu
    co.il
    co.in
    co.jp
    co.kr
    co.nz
    co.tz
    co.uk
    co.za
    com.ar
    com.au
    com.br
    com.cn
    com.kr
    com.mx
    com.pe
    com.pl
    com.sg
    com.tr
    com.ua
    com.uk
    com.vn
    edu.au
    me.uk
    net.au
    net.br
    net.cn
    net.il
    net.in
    net.kr
    net.nz
    net.pl
    net.tr
    net.ua
    net.uk
    net.vn
    or.kr
    or.tz
    org.au
    org.br
    org.cn
    org.nz
    org.pl
    org.tr
    org.ua
    org.uk
  )

  @spec bulk_import(String.t(), keyword()) :: %{
          added: [String.t()],
          skipped: [String.t()],
          ignored: [{String.t(), term()}],
          file_dupes: [String.t()]
        }
  def bulk_import(text, opts \\ []) when is_binary(text) do
    lines =
      text
      |> String.split(~r/\r?\n/)
      |> Enum.map(&String.trim/1)
      |> Enum.map(&strip_scheme_and_path/1)
      |> Enum.reject(&(&1 == ""))

    {unique_lines, dupes} =
      Enum.reduce(lines, {[], MapSet.new(), []}, fn name, {uniq, seen, dupes_acc} ->
        normalized = String.downcase(name)

        if MapSet.member?(seen, normalized) do
          {uniq, seen, [name | dupes_acc]}
        else
          {[name | uniq], MapSet.put(seen, normalized), dupes_acc}
        end
      end)
      |> then(fn {uniq, _seen, dupes} -> {Enum.reverse(uniq), dupes} end)

    {valid, ignored_invalid} =
      Enum.reduce(unique_lines, {[], []}, fn name, {valid, ignored} ->
        case classify_import_line(name) do
          {:ok, normalized} -> {[{name, normalized} | valid], ignored}
          {:error, reason} -> {valid, [{name, reason} | ignored]}
        end
      end)

    valid = Enum.reverse(valid)

    existing =
      case valid do
        [] ->
          MapSet.new()

        _ ->
          names = Enum.map(valid, fn {_orig, normalized} -> normalized end)

          Domain
          |> where([d], d.name in ^names)
          |> select([d], d.name)
          |> Repo.all()
          |> MapSet.new()
      end

    {added, skipped, ignored_inserts} =
      Enum.reduce(valid, {[], [], []}, fn {orig_name, normalized}, {added, skipped, ignored} ->
        if normalized in existing do
          {added, [normalized | skipped], ignored}
        else
          case Domains.create_domain(%{name: normalized, type: :domain}, opts) do
            {:ok, domain} ->
              {[domain.name | added], skipped, ignored}

            {:error, cs} ->
              {added, skipped, [{orig_name, ChangesetErrors.format(cs)} | ignored]}
          end
        end
      end)

    %{
      added: Enum.reverse(added),
      skipped: Enum.reverse(skipped),
      ignored: Enum.reverse(ignored_inserts) ++ Enum.reverse(ignored_invalid),
      file_dupes: Enum.reverse(dupes)
    }
  end

  defp strip_scheme_and_path(name) do
    name
    |> String.replace_prefix("https://", "")
    |> String.replace_prefix("http://", "")
    |> String.split("/")
    |> List.first()
    |> String.trim()
  end

  defp classify_import_line(name) do
    normalized = String.downcase(name)

    cond do
      not valid_domain_format?(normalized) ->
        {:error, "invalid format"}

      not apex_domain?(normalized) ->
        {:error, "not an apex domain (subdomain detected)"}

      true ->
        {:ok, normalized}
    end
  end

  defp valid_domain_format?(name) do
    Regex.match?(~r/^[a-z0-9]([a-z0-9\-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9\-]*[a-z0-9])?)+$/, name)
  end

  defp apex_domain?(name) do
    labels = String.split(name, ".")
    count = length(labels)

    cond do
      count == 1 ->
        false

      count == 2 ->
        true

      count == 3 ->
        suffix = Enum.take(labels, -2) |> Enum.join(".")
        Enum.member?(@multi_part_tlds, suffix)

      count >= 4 ->
        false
    end
  end
end
