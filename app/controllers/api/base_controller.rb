module Api
  # JSON API for the React app (session cookie + CSRF) and the native iOS app
  # (`Authorization: Bearer <ApiToken>`, no cookie, no CSRF). Every record is
  # reached through current_user.
  class BaseController < ApplicationController
    include IdempotentCreates

    prepend_before_action :authenticate_api_token, if: :bearer_token
    skip_forgery_protection if: :bearer_token

    rescue_from ActiveRecord::RecordNotFound do
      render json: { error: "not_found" }, status: :not_found
    end
    rescue_from ActiveRecord::RecordInvalid do |e|
      render json: { error: "invalid", messages: e.record.errors.full_messages }, status: :unprocessable_content
    end
    rescue_from ActionController::ParameterMissing do |e|
      render json: { error: "bad_request", message: e.message }, status: :bad_request
    end
    # A home-screen web app can sit open for days; if its CSRF token goes stale
    # the client fetches a fresh one from /api/me and retries.
    rescue_from ActionController::InvalidAuthenticityToken do
      render json: { error: "invalid_csrf" }, status: :unprocessable_content
    end

    private

    def bearer_token
      return @bearer_token if defined?(@bearer_token)

      @bearer_token = request.authorization.to_s[/\ABearer (.+)\z/, 1]
    end

    def current_api_token
      @current_api_token
    end

    # Signs the token's user in for this request only (nothing is stored in
    # the session).
    def authenticate_api_token
      token = ApiToken.authenticate(bearer_token)
      return render(json: { error: "unauthenticated" }, status: :unauthorized) unless token

      token.touch_used!
      @current_api_token = token
      sign_in(:user, token.user, store: false)
    end

    def parse_date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      raise ActiveRecord::RecordNotFound
    end
  end
end
