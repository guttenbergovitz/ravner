defmodule Ravner.Scans.BodyLimit do
  @moduledoc """
  Streaming response-body cap for scanner requests.

  Req reads a whole body into memory before any analysis. A target that serves a huge
  body would make a scan allocate it all. `capped/1` returns a Req `into:` function that
  stops reading once `max_bytes` have arrived and keeps the prefix.
  """

  @doc "Req `into:` function that keeps at most `max_bytes` of the response body."
  @spec capped(pos_integer()) :: (term(), term() -> term())
  def capped(max_bytes) when is_integer(max_bytes) and max_bytes > 0 do
    fn {:data, data}, {req, resp} ->
      body = if is_binary(resp.body), do: resp.body, else: ""
      total = body <> data

      if byte_size(total) > max_bytes do
        {:halt, {req, %{resp | body: binary_part(total, 0, max_bytes)}}}
      else
        {:cont, {req, %{resp | body: total}}}
      end
    end
  end
end
