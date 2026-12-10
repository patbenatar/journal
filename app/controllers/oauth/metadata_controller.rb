module Oauth
  # Discovery documents ChatGPT reads before connecting:
  #   RFC 9728 protected-resource metadata (which server guards /mcp) and
  #   RFC 8414 authorization-server metadata (endpoints, PKCE, CIMD support).
  class MetadataController < ActionController::API
    include OauthUrls

    def protected_resource
      render json: {
        resource: mcp_resource_url,
        authorization_servers: [ issuer ],
        scopes_supported: [ OauthToken::SCOPE ],
        bearer_methods_supported: [ "header" ],
        resource_name: "Journal"
      }
    end

    def authorization_server
      render json: {
        issuer: issuer,
        authorization_endpoint: "#{issuer}/oauth/authorize",
        token_endpoint: "#{issuer}/oauth/token",
        registration_endpoint: "#{issuer}/oauth/register",
        revocation_endpoint: "#{issuer}/oauth/revoke",
        # Every grant comes with a refresh token; offline_access says so in
        # the way ChatGPT's connector setup checks for.
        scopes_supported: [ OauthToken::SCOPE, "offline_access" ],
        response_types_supported: [ "code" ],
        grant_types_supported: [ "authorization_code", "refresh_token" ],
        code_challenge_methods_supported: [ "S256" ],
        token_endpoint_auth_methods_supported: [ "none" ],
        client_id_metadata_document_supported: true
      }
    end
  end
end
