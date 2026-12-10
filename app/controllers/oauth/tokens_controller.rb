module Oauth
  # Token endpoint (authorization_code with PKCE, refresh_token with rotation)
  # and RFC 7009 revocation. Clients are public: no secret, PKCE instead.
  class TokensController < ActionController::API
    rate_limit to: 60, within: 1.minute

    before_action { response.headers["Cache-Control"] = "no-store" }
    around_action :record_event, only: :create

    def create
      case params[:grant_type]
      when "authorization_code" then exchange_code
      when "refresh_token" then refresh
      else oauth_error("unsupported_grant_type")
      end
    end

    # Always 200, whether or not the token was known (RFC 7009).
    def revoke
      token = params[:token].to_s
      record = OauthToken.find_by(access_digest: OauthToken.digest(token)) ||
        OauthToken.find_by(refresh_digest: OauthToken.digest(token))
      record&.revoke! if record && record.oauth_client.client_id == client_id
      head :ok
    end

    private

    def exchange_code
      code = OauthAuthorizationCode.find_by_code(params[:code])
      return oauth_error("invalid_grant", "unknown code") unless code

      # A replayed code is a sign of theft: refuse it.
      return oauth_error("invalid_grant", "code expired or already used") unless code.usable?
      return oauth_error("invalid_grant", "client mismatch") unless code.oauth_client.client_id == client_id
      return oauth_error("invalid_grant", "redirect_uri mismatch") unless params[:redirect_uri].blank? || params[:redirect_uri] == code.redirect_uri
      return oauth_error("invalid_grant", "PKCE verification failed") unless code.verifier_matches?(params[:code_verifier])

      claimed = OauthAuthorizationCode.where(id: code.id, used_at: nil).update_all(used_at: Time.current)
      return oauth_error("invalid_grant", "code already used") if claimed.zero?

      @token, body = OauthToken.issue!(user: code.user, oauth_client: code.oauth_client, scope: code.scope)
      render json: body
    end

    def refresh
      @token = OauthToken.find_for_refresh(params[:refresh_token])
      unless @token
        @refusal = OauthToken.refresh_refusal_reason(params[:refresh_token])
        return oauth_error("invalid_grant", "unknown or expired refresh token")
      end
      return oauth_error("invalid_grant", "client mismatch") unless @token.oauth_client.client_id == client_id

      render json: @token.rotate!
    end

    # Public clients send client_id in the body; tolerate HTTP Basic too.
    def client_id
      return params[:client_id].to_s if params[:client_id].present?

      user, = ActionController::HttpAuthentication::Basic.user_name_and_password(request) if request.authorization.to_s.start_with?("Basic ")
      CGI.unescape(user.to_s)
    end

    # One ConnectorEvent per token request: which grant, whether it worked,
    # and why not. Never the codes or tokens themselves.
    def record_event
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield
    ensure
      outcome = response.successful? ? "ok" : (@oauth_error || "error")
      ConnectorEvent.record(kind: "oauth", name: params[:grant_type].to_s.first(40), outcome: outcome,
                            user: @token&.user, oauth_token_id: @token&.id,
                            duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round,
                            reason: @refusal || @oauth_error_description, client: client_id.to_s.first(120).presence)
    end

    def oauth_error(error, description = nil)
      @oauth_error, @oauth_error_description = error, description
      render json: { error: error, error_description: description }.compact, status: :bad_request
    end
  end
end
