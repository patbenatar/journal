module Oauth
  # The consent screen. ChatGPT opens /oauth/authorize in the user's browser;
  # they sign in (Devise brings them back here) and choose Allow or Not now.
  # Until the client and redirect_uri check out, errors are shown here rather
  # than redirected, so the endpoint can't be used to bounce people elsewhere.
  class AuthorizationsController < ApplicationController
    layout "application"

    before_action :load_request

    def new
    end

    def create
      return redirect_back_with(error: "access_denied") unless params[:decision] == "allow"

      _, code = OauthAuthorizationCode.issue!(
        user: current_user, oauth_client: @client, redirect_uri: @redirect_uri,
        code_challenge: params[:code_challenge], scope: OauthToken::SCOPE, resource: params[:resource].presence
      )
      redirect_back_with(code: code)
    end

    private

    def load_request
      @client = ClientLookup.call(params[:client_id])
      @redirect_uri = params[:redirect_uri].presence || (@client.redirect_uris.one? ? @client.redirect_uris.first : nil)
      return render_problem("This app didn't say where to return to.") unless @redirect_uri
      return render_problem("This app asked to return to an address it hasn't registered.") unless @client.redirect_uri?(@redirect_uri)

      if params[:response_type] != "code"
        redirect_back_with(error: "unsupported_response_type")
      elsif params[:code_challenge].blank? || params[:code_challenge_method] != "S256"
        redirect_back_with(error: "invalid_request", error_description: "PKCE with S256 is required")
      end
    rescue ClientLookup::Invalid => e
      Rails.logger.info("[oauth] rejected client #{params[:client_id].to_s.truncate(200)}: #{e.message}")
      render_problem("This app couldn't be verified, so it can't connect to your journal.")
    end

    def redirect_back_with(**result)
      uri = URI.parse(@redirect_uri)
      query = URI.decode_www_form(uri.query.to_s) + result.merge(state: params[:state].presence, iss: request.base_url).compact.to_a
      uri.query = URI.encode_www_form(query)
      redirect_to uri.to_s, allow_other_host: true
    end

    def render_problem(message)
      @problem = message
      render :problem, status: :bad_request
    end
  end
end
