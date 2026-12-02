require "test_helper"

class McpTestProbeTest < ActionDispatch::IntegrationTest
  setup { ENV["MCP_TEST_TOKEN"] = "s3cret" }
  teardown { ENV.delete("MCP_TEST_TOKEN") }

  test "hidden without the right token" do
    post "/mcp-test/wrong", params: { jsonrpc: "2.0", id: 1, method: "tools/list" }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :not_found
  end

  test "speaks enough MCP to list and call tools" do
    rpc = ->(body) { post "/mcp-test/s3cret", params: body.to_json, headers: { "Content-Type" => "application/json" }; response.parsed_body }

    assert_equal "journal-probe", rpc.(jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-06-18" }).dig("result", "serverInfo", "name")
    assert_equal %w[journal_probe_read journal_probe_write], rpc.(jsonrpc: "2.0", id: 2, method: "tools/list").dig("result", "tools").map { |t| t["name"] }
    text = rpc.(jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "journal_probe_write", arguments: { prompt: "Hi" } }).dig("result", "content", 0, "text")
    assert_includes text, "Recorded"
  end
end
