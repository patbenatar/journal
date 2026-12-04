# /mcp — the Journal MCP server (Mcp::Server) for the user's ChatGPT, guarded
# by OAuth bearer tokens (app/controllers/oauth). Streamable HTTP with plain
# JSON responses; there is nothing to stream, so GET (SSE) is 405.
class McpController < ActionController::API
  include OauthUrls

  before_action :authenticate

  def create
    message = JSON.parse(request.raw_post)
    return render(json: rpc_error(-32600, "Batching isn't supported"), status: :bad_request) if message.is_a?(Array)

    reply = Mcp::Server.new(@token.user).handle(message)
    reply ? render(json: reply) : head(:accepted)
  rescue JSON::ParserError
    render json: rpc_error(-32700, "Parse error"), status: :bad_request
  end

  def stream
    head :method_not_allowed
  end

  private

  def authenticate
    bearer = request.authorization.to_s[/\ABearer (.+)\z/, 1]
    @token = OauthToken.authenticate(bearer)
    if @token
      @token.touch_used!
    else
      error = bearer ? %(, error="invalid_token") : ""
      response.headers["WWW-Authenticate"] = %(Bearer resource_metadata="#{resource_metadata_url}", scope="#{OauthToken::SCOPE}"#{error})
      render json: { error: "unauthorized" }, status: :unauthorized
    end
  end

  def rpc_error(code, message)
    { jsonrpc: "2.0", id: nil, error: { code: code, message: message } }
  end
end
