defmodule Ravner.Scans.MailAuditTest do
  use ExUnit.Case, async: false

  alias Ravner.Scans.MailAudit

  defmodule Dns do
    def txt(name), do: Map.get(Application.get_env(:ravner, :mail_test_records), name)
  end

  setup do
    previous = Application.get_env(:ravner, :mail_txt_resolver)
    Application.put_env(:ravner, :mail_txt_resolver, Dns)
    on_exit(fn -> Application.put_env(:ravner, :mail_txt_resolver, previous) end)
  end

  defp audit(spf, dmarc) do
    Application.put_env(:ravner, :mail_test_records, %{
      "acme.test" => spf,
      "_dmarc.acme.test" => dmarc
    })

    MailAudit.audit("acme.test")
  end

  defp titles({:ok, findings}), do: Enum.map(findings, &{&1.severity, &1.title})

  test "strict records raise nothing" do
    assert titles(audit({:ok, ["v=spf1 -all"]}, {:ok, ["v=DMARC1; p=reject"]})) == []
  end

  test "missing records are reported" do
    assert titles(audit({:ok, ["unrelated"]}, {:error, :nxdomain})) ==
             [{"medium", "No SPF record"}, {"medium", "No DMARC policy"}]
  end

  test "permissive records are reported" do
    assert titles(audit({:ok, ["v=spf1 +all"]}, {:ok, ["v=DMARC1; p=none; sp=reject"]})) ==
             [{"high", "SPF allows any server to send"}, {"low", "DMARC only monitors"}]
  end

  test "a failed lookup is an error, not a missing record" do
    assert {:error, _} = audit({:error, :timeout}, {:ok, []})
    assert {:error, _} = audit({:ok, ["v=spf1 -all"]}, {:error, :servfail})
    assert {:error, _} = audit({:error, :nxdomain}, {:ok, []})
  end
end
