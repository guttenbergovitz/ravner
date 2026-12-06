[
  # Gettext generates plural functions that cause call_without_opaque warnings in newer Elixir/OTP versions.
  {"lib/ravner_web/gettext.ex", :call_without_opaque},
  # Phoenix LiveReloader is only compiled in dev mode and not included in the standard PLT.
  {"lib/ravner_web/endpoint.ex", :unknown_function}
]
