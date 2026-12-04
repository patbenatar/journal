module Oauth
  # RFC 7591 dynamic client registration, for clients that don't use a Client
  # ID Metadata Document. Clients are public (PKCE, no secret); the user still
  # approves every connection on the consent screen.
  class RegistrationsController < ActionController::API
    rate_limit to: 10, within: 1.hour, only: :create

    def create
      body = JSON.parse(request.raw_post.presence || "{}")
      uris = Array(body["redirect_uris"]).grep(String)
      unless uris.any? && uris.all? { |u| acceptable_redirect?(u) }
        return render json: { error: "invalid_redirect_uri", error_description: "redirect_uris must be https URLs" }, status: :bad_request
      end

      client = OauthClient.create!(
        client_id: SecureRandom.uuid, registered: true, redirect_uris: uris.first(10),
        name: body["client_name"].to_s.strip.presence&.truncate(80) || URI(uris.first).host
      )
      render status: :created, json: {
        client_id: client.client_id,
        client_id_issued_at: client.created_at.to_i,
        client_name: client.name,
        redirect_uris: client.redirect_uris,
        grant_types: %w[authorization_code refresh_token],
        response_types: %w[code],
        token_endpoint_auth_method: "none"
      }
    rescue JSON::ParserError
      render json: { error: "invalid_client_metadata" }, status: :bad_request
    end

    private

    def acceptable_redirect?(uri)
      parsed = URI.parse(uri)
      parsed.fragment.nil? && (parsed.is_a?(URI::HTTPS) || (parsed.is_a?(URI::HTTP) && parsed.host == "localhost"))
    rescue URI::InvalidURIError
      false
    end
  end
end
