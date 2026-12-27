defmodule Ravner.CleanMailDns do
  @moduledoc "DNS records that raise no finding, so scans in tests do not query real DNS."

  def txt("_dmarc." <> _), do: {:ok, ["v=DMARC1; p=reject"]}
  def txt(_), do: {:ok, ["v=spf1 -all"]}

  def cname(_), do: {:ok, nil}
end
