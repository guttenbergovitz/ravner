defmodule Ravner.Vulns.Cvss do
  @moduledoc """
  CVSS v3.0 / v3.1 base score from a vector string.

  The score is computed from the vector, not read from a heuristic over its
  text. Vectors that are not v3.x (for example pure CVSS v2) return
  `{:error, :unsupported_version}`; callers should keep the source's own score
  and say so.

  Severity bands (CVSS v3 qualitative scale): 0.0 none, 0.1-3.9 low,
  4.0-6.9 medium, 7.0-8.9 high, 9.0-10.0 critical.
  """

  @av %{"N" => 0.85, "A" => 0.62, "L" => 0.55, "P" => 0.2}
  @ac %{"L" => 0.77, "H" => 0.44}
  @pr_unchanged %{"N" => 0.85, "L" => 0.62, "H" => 0.27}
  @pr_changed %{"N" => 0.85, "L" => 0.68, "H" => 0.5}
  @ui %{"N" => 0.85, "R" => 0.62}
  @cia %{"H" => 0.56, "L" => 0.22, "N" => 0.0}

  @doc "Base score (float, one decimal) and severity band for a CVSS v3.x vector."
  @spec score(String.t()) :: {:ok, float(), String.t()} | {:error, atom()}
  def score("CVSS:3" <> _ = vector) do
    with {:ok, m} <- metrics(vector) do
      base = base_score(m)
      {:ok, base, severity(base)}
    end
  end

  def score(_), do: {:error, :unsupported_version}

  @doc "Severity band for a numeric CVSS v3 base score."
  @spec severity(number()) :: String.t()
  def severity(score) when score == 0, do: "none"
  def severity(score) when score < 4.0, do: "low"
  def severity(score) when score < 7.0, do: "medium"
  def severity(score) when score < 9.0, do: "high"
  def severity(_score), do: "critical"

  defp metrics(vector) do
    parts =
      vector
      |> String.split("/")
      |> Enum.drop(1)
      |> Enum.flat_map(fn part ->
        case String.split(part, ":", parts: 2) do
          [k, v] -> [{k, v}]
          _ -> []
        end
      end)
      |> Map.new()

    keys = ~w(AV AC PR UI S C I A)

    if Enum.all?(keys, &Map.has_key?(parts, &1)) do
      {:ok, parts}
    else
      {:error, :incomplete_vector}
    end
  end

  defp base_score(m) do
    changed? = m["S"] == "C"

    pr = if changed?, do: @pr_changed[m["PR"]], else: @pr_unchanged[m["PR"]]

    iss = 1 - (1 - @cia[m["C"]]) * (1 - @cia[m["I"]]) * (1 - @cia[m["A"]])

    impact =
      if changed? do
        7.52 * (iss - 0.029) - 3.25 * :math.pow(iss - 0.02, 15)
      else
        6.42 * iss
      end

    exploitability = 8.22 * @av[m["AV"]] * @ac[m["AC"]] * pr * @ui[m["UI"]]

    cond do
      impact <= 0 ->
        0.0

      changed? ->
        roundup(min(1.08 * (impact + exploitability), 10))

      true ->
        roundup(min(impact + exploitability, 10))
    end
  end

  # CVSS "Roundup": smallest value with one decimal that is >= x, free of float noise.
  defp roundup(x) do
    i = round(x * 100_000)

    if rem(i, 10_000) == 0 do
      i / 100_000
    else
      (div(i, 10_000) + 1) / 10
    end
  end
end
