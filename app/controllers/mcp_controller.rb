# /mcp — the Journal MCP server (Mcp::Server) for the user's ChatGPT, guarded
# by OAuth bearer tokens (app/controllers/oauth). Streamable HTTP with plain
# JSON responses; there is nothing to stream, so GET (SSE) is 405.
#
# Every request is recorded as a ConnectorEvent (outcome, timing, and whether
# ChatGPT sent it from a device or from an unattended run), so scheduled runs
# can be compared with interactive ones after the fact.
class McpController < ActionController::API
  include OauthUrls

  around_action :record_event
  before_action :authenticate

  def create
    @message = JSON.parse(request.raw_post)
    return render(json: rpc_error(-32600, "Batching isn't supported"), status: :bad_request) if @message.is_a?(Array)

    @server = Mcp::Server.new(@token.user)
    reply = @server.handle(@message)
    reply ? render(json: reply) : head(:accepted)
  rescue JSON::ParserError
    render json: rpc_error(-32700, "Parse error"), status: :bad_request
  rescue StandardError => e
    # Answer in JSON-RPC rather than an HTML 500, so ChatGPT reports a clear
    # failure instead of an unreadable one.
    @failure = e.class.name
    Rails.logger.error("[mcp] #{e.class}: #{e.message.truncate(200)}")
    id = @message.is_a?(Hash) ? @message["id"] : nil
    render json: rpc_error(-32603, "Journal had a server error and didn't finish this request. Nothing was changed; it's safe to try again.", id: id),
           status: :internal_server_error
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
      @refusal = OauthToken.refusal_reason(bearer)
      error = bearer ? %(, error="invalid_token") : ""
      response.headers["WWW-Authenticate"] = %(Bearer resource_metadata="#{resource_metadata_url}", scope="#{OauthToken::SCOPE}"#{error})
      render json: { error: "unauthorized" }, status: :unauthorized
    end
  end

  def record_event
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
  ensure
    duration = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
    if @refusal
      ConnectorEvent.record(kind: "auth", name: request.method, outcome: @refusal, duration_ms: duration, **request_context)
    else
      diagnostics = @server&.diagnostics || {}
      outcome = @failure ? "error" : diagnostics.delete(:outcome) || (response.successful? ? "ok" : "error")
      ConnectorEvent.record(kind: "mcp", name: diagnostics.delete(:name) || rpc_method, outcome: outcome,
                            user: @token&.user, oauth_token_id: @token&.id, duration_ms: duration,
                            status: response.status, failure: @failure, **diagnostics, **request_context)
    end
  end

  def rpc_method
    @message.is_a?(Hash) ? @message["method"].to_s.first(40) : request.method
  end

  # Where the request came from, without anything personal. ChatGPT sends
  # its app's user agent from a person's device and leaves it empty when a
  # scheduled task runs unattended; session and subject are fingerprinted.
  def request_context
    meta = @message.is_a?(Hash) ? @message.dig("params", "_meta") : nil
    meta = {} unless meta.is_a?(Hash)
    agent = meta["openai/userAgent"].to_s
    {
      origin: meta.empty? ? nil : (agent.empty? ? "unattended" : "device"),
      app: agent[/\A[^(]*\([^;)]*/]&.strip&.first(80),
      session: ConnectorEvent.fingerprint(meta["openai/session"]),
      subject: ConnectorEvent.fingerprint(meta["openai/subject"]),
      protocol: request.headers["MCP-Protocol-Version"].presence&.first(20),
      ua: request.user_agent.to_s.first(60).presence
    }
  end

  def rpc_error(code, message, id: nil)
    { jsonrpc: "2.0", id: id, error: { code: code, message: message } }
  end
end
