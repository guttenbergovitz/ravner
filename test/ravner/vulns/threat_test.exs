defmodule Ravner.Vulns.ThreatTest do
  use ExUnit.Case, async: true

  alias Ravner.Vulns.{Epss, Finding, Kev, Threat}

  # Shapes follow the CISA KEV JSON feed and the FIRST EPSS API.
  @kev_feed %{
    "catalogVersion" => "2026.12.01",
    "dateReleased" => "2026-12-01T00:00:00Z",
    "vulnerabilities" => [
      %{
        "cveID" => "CVE-2021-44228",
        "vendorProject" => "Apache",
        "product" => "Log4j2",
        "vulnerabilityName" => "Apache Log4j2 RCE",
        "dateAdded" => "2021-12-10",
        "dueDate" => "2021-12-24",
        "knownRansomwareCampaignUse" => "Known",
        "requiredAction" => "Apply updates"
      }
    ]
  }

  @epss_ok %{
    "status" => "OK",
    "data" => [
      %{
        "cve" => "CVE-2021-44228",
        "epss" => "0.975060000",
        "percentile" => "0.999540000",
        "date" => "2026-12-16"
      },
      %{"cve" => "CVE-2099-0001", "epss" => "1.5", "percentile" => "0.1", "date" => "2026-12-16"}
    ]
  }

  defp finding(cve),
    do: %Finding{
      id: cve || "GHSA-x",
      cve: cve,
      ecosystem: "npm",
      package: "p",
      version: "1",
      sources: ["osv"]
    }

  describe "KEV" do
    test "a listed CVE carries its due date and ransomware flag" do
      {:ok, cat} = Kev.parse(@kev_feed)

      assert {:listed, entry} = Kev.status(cat, "CVE-2021-44228")
      assert entry.due_date == "2021-12-24"
      assert entry.ransomware
    end

    test "a catalogue that was read and does not list the CVE is not_listed" do
      {:ok, cat} = Kev.parse(@kev_feed)
      assert Kev.status(cat, "CVE-2099-0001") == :not_listed
    end

    test "no catalogue is unknown, never not_listed" do
      assert Kev.status({:error, :timeout}, "CVE-2021-44228") == :unknown
    end

    test "lookup is case-insensitive" do
      {:ok, cat} = Kev.parse(@kev_feed)
      assert {:listed, _} = Kev.status(cat, "cve-2021-44228")
    end

    test "fetch reports HTTP errors and invalid bodies" do
      assert {:error, {:http, 503}} = Kev.fetch(get: fn _ -> {:ok, 503, ""} end)
      assert {:error, :invalid_catalogue} = Kev.fetch(get: fn _ -> {:ok, 200, "<html>"} end)
    end

    test "fetch parses a 200 response" do
      assert {:ok, %Kev{version: "2026.12.01"}} =
               Kev.fetch(get: fn _ -> {:ok, 200, Jason.encode!(@kev_feed)} end)
    end
  end

  describe "EPSS" do
    test "a score is kept; values outside [0,1] are rejected, not clamped" do
      res = Epss.fetch(["CVE-2021-44228", "CVE-2099-0001"], get: fn _ -> {:ok, 200, @epss_ok} end)

      assert {:ok, %{epss: epss}} = Epss.state(res, "CVE-2021-44228")
      assert_in_delta epss, 0.97506, 1.0e-6
      assert Epss.state(res, "CVE-2099-0001") == :missing
    end

    test "a failed batch is unavailable, not a low score" do
      res = Epss.fetch(["CVE-2021-44228"], get: fn _ -> {:error, :timeout} end)
      assert Epss.state(res, "CVE-2021-44228") == :unavailable
      assert res.error == :timeout
    end

    test "requests are chunked at 100 ids" do
      test_pid = self()
      ids = for i <- 1..150, do: "CVE-2024-#{String.pad_leading(Integer.to_string(i), 4, "0")}"

      Epss.fetch(ids,
        get: fn url ->
          send(
            test_pid,
            {:chunk,
             url
             |> URI.parse()
             |> Map.get(:query)
             |> URI.decode_query()
             |> Map.fetch!("cve")
             |> String.split(",")
             |> length()}
          )

          {:ok, 200, %{"data" => []}}
        end
      )

      assert_received {:chunk, 100}
      assert_received {:chunk, 50}
    end

    test "no CVE means no_cve" do
      assert Epss.state(%{scores: %{}, unavailable: [], error: nil}, nil) == :no_cve
    end
  end

  describe "Threat.enrich" do
    test "a listed, scored CVE gets both fields" do
      {:ok, cat} = Kev.parse(@kev_feed)
      epss = Epss.fetch(["CVE-2021-44228"], get: fn _ -> {:ok, 200, @epss_ok} end)

      [f] = Threat.enrich([finding("CVE-2021-44228")], {:ok, cat}, epss)

      assert f.kev_status == "listed"
      assert f.kev_entry.ransomware
      assert f.epss_status == "ok"
      assert_in_delta f.epss_score, 0.97506, 1.0e-6
      assert f.epss_date == "2026-12-16"
    end

    test "catalogue down: kev unknown, EPSS still applied, note names the gap" do
      epss = Epss.fetch(["CVE-2021-44228"], get: fn _ -> {:ok, 200, @epss_ok} end)

      [f] = Threat.enrich([finding("CVE-2021-44228")], {:error, :timeout}, epss)
      assert f.kev_status == "unknown"
      assert f.epss_status == "ok"

      assert Enum.any?(
               Threat.notes({:error, :timeout}, epss),
               &(&1 =~ "KEV catalogue unavailable")
             )
    end

    test "EPSS failed: status unavailable, score nil, not zero" do
      {:ok, cat} = Kev.parse(@kev_feed)
      epss = Epss.fetch(["CVE-2021-44228"], get: fn _ -> {:error, :timeout} end)

      [f] = Threat.enrich([finding("CVE-2021-44228")], {:ok, cat}, epss)
      assert f.epss_status == "unavailable"
      assert f.epss_score == nil
      assert Enum.any?(Threat.notes({:ok, cat}, epss), &(&1 =~ "probability unknown, not zero"))
    end

    test "a GHSA finding without a CVE is no_cve for both sources" do
      [f] =
        Threat.enrich([finding(nil)], {:ok, %Kev{}}, %{scores: %{}, unavailable: [], error: nil})

      assert f.kev_status == "no_cve"
      assert f.epss_status == "no_cve"
    end

    test "no notes when every source answered" do
      {:ok, cat} = Kev.parse(@kev_feed)
      assert Threat.notes({:ok, cat}, %{scores: %{}, unavailable: [], error: nil}) == []
    end
  end
end
