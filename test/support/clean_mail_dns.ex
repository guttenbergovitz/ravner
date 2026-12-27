defmodule Ravner.CleanMailDns do
  @moduledoc "Mail records that raise no finding, so scans in tests do not query real DNS."

  def txt("_dmarc." <> _), do: {:ok, ["v=DMARC1; p=reject"]}
  def txt(_), do: {:ok, ["v=spf1 -all"]}
end
