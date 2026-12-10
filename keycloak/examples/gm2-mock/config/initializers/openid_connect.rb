# frozen_string_literal: true

# Calls to Keycloak must fail fast when it is down, so GM2 can answer 503 instead of hanging (AUTH-8).
OpenIDConnect.http_config do |faraday|
  faraday.options.open_timeout = 3
  faraday.options.timeout = 5
end
