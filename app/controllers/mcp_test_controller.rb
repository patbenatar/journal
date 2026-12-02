# TEMPORARY feasibility probe for the ChatGPT ↔ MCP plan (PLAN.md, phase 2).
# A minimal, no-auth MCP server (streamable HTTP, JSON responses) behind a
# secret path (MCP_TEST_TOKEN). It touches no journal data: it only records
# that ChatGPT called its tools, so we can learn whether a scheduled task can
# call a custom connector unattended, and whether write tools need approval.
# Delete this controller + its routes once the test is done.
class McpTestController < ActionController::Base
  skip_forgery_protection
  before_action :check_token

  CALLS_KEY = "mcp_test_calls".freeze

  TOOLS = [
    {
      name: "journal_probe_read",
      title: "Journal probe (read)",
      description: "Read-only connectivity check for the Journal app. Returns today's date and a test phrase.",
      inputSchema: { type: "object", properties: { note: { type: "string", description: "Optional note" } } },
      annotations: { readOnlyHint: true }
    },
    {
      name: "journal_probe_write",
      title: "Journal probe (write)",
      description: "Write-action check for the Journal app: records a short test journaling prompt.",
      inputSchema: {
        type: "object",
        properties: { prompt: { type: "string", description: "A journaling prompt to record" } },
        required: [ "prompt" ]
      },
      annotations: { readOnlyHint: false, destructiveHint: false, openWorldHint: false }
    }
  ].freeze

  def rpc
    message = JSON.parse(request.raw_post)
    return head(:accepted) unless message["id"] # notifications

    result = case message["method"]
    when "initialize"
      {
        protocolVersion: message.dig("params", "protocolVersion") || "2025-06-18",
        capabilities: { tools: {} },
        serverInfo: { name: "journal-probe", version: "0.1" }
      }
    when "ping" then {}
    when "tools/list" then { tools: TOOLS }
    when "tools/call" then call_tool(message["params"] || {})
    else
      return render(json: { jsonrpc: "2.0", id: message["id"], error: { code: -32601, message: "Method not found" } })
    end
    render json: { jsonrpc: "2.0", id: message["id"], result: result }
  rescue JSON::ParserError
    render json: { jsonrpc: "2.0", id: nil, error: { code: -32700, message: "Parse error" } }, status: :bad_request
  end

  def sse_unsupported
    head :method_not_allowed
  end

  # GET /mcp-test/:token/calls — what ChatGPT has called so far.
  def calls
    render json: { calls: Rails.cache.read(CALLS_KEY) || [] }
  end

  private

  def check_token
    expected = ENV["MCP_TEST_TOKEN"].to_s
    head :not_found unless expected.present? && ActiveSupport::SecurityUtils.secure_compare(params[:token].to_s, expected)
  end

  def call_tool(params)
    name = params["name"]
    args = params["arguments"] || {}
    record(name, args)
    text = case name
    when "journal_probe_read" then "OK from Journal. Today is #{Date.current.iso8601}. Test phrase: blue heron."
    when "journal_probe_write" then "Recorded your prompt in Journal: #{args['prompt'].to_s.truncate(200)}"
    else return { content: [ { type: "text", text: "Unknown tool" } ], isError: true }
    end
    { content: [ { type: "text", text: text } ] }
  end

  def record(name, args)
    entry = { tool: name, arguments: args, at: Time.current.iso8601, user_agent: request.user_agent.to_s.truncate(120) }
    Rails.logger.info("[mcp-test] #{entry.to_json}")
    Rails.cache.write(CALLS_KEY, ((Rails.cache.read(CALLS_KEY) || []) + [ entry ]).last(50))
  end
end
