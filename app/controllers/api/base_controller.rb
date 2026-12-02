module Api
  # JSON API for the React app (and, later, the native iOS app). Session-cookie
  # auth via Devise; every record is reached through current_user.
  class BaseController < ApplicationController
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

    def parse_date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      raise ActiveRecord::RecordNotFound
    end
  end
end
