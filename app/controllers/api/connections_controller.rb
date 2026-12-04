module Api
  # Apps connected over OAuth (ChatGPT), listed in /api/me. Disconnecting
  # revokes the connection's tokens immediately.
  class ConnectionsController < BaseController
    def destroy
      current_user.oauth_tokens.active.find(params[:id]).revoke!
      head :no_content
    end
  end
end
