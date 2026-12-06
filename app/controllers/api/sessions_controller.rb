module Api
  # Sign in for the native app: email + password → a bearer token for this
  # device. Signing out deletes the device's token.
  class SessionsController < BaseController
    skip_before_action :authenticate_user!, only: :create
    # Returns a token in the body and never touches the session cookie, so
    # there's nothing for a forged request to ride on.
    skip_forgery_protection only: :create
    rate_limit to: 10, within: 3.minutes, only: :create,
               with: -> { render json: { error: "rate_limited", message: "Too many tries. Wait a few minutes, then try again." }, status: :too_many_requests }

    def create
      user = User.find_for_authentication(email: params[:email].to_s)
      unless user&.valid_password?(params[:password].to_s)
        return render json: { error: "invalid_credentials", message: "That email and password don't match." }, status: :unauthorized
      end

      _record, token = ApiToken.issue!(user: user, name: params[:device_name])
      render json: { token: token }, status: :created
    end

    def destroy
      current_api_token&.destroy!
      head :no_content
    end
  end
end
