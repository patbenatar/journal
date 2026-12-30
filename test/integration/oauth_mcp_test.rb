require "test_helper"

# The ChatGPT connector end to end: discovery, consent, PKCE code exchange,
# refresh rotation, and the MCP tools behind the bearer token.
class OauthMcpTest < ActionDispatch::IntegrationTest
  CLIENT_ID = "https://chatgpt.com/oauth/client.json".freeze
  REDIRECT = "https://chatgpt.com/connector_platform_oauth_redirect".freeze

  setup do
    @user = create_user
    @verifier = SecureRandom.urlsafe_base64(48)
    @challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(@verifier), padding: false)
    stub_request(:get, CLIENT_ID).to_return(
      status: 200, headers: { "Content-Type" => "application/json" },
      body: { client_id: CLIENT_ID, client_name: "ChatGPT", redirect_uris: [ REDIRECT ] }.to_json
    )
  end

  def with_dns(*addresses)
    original = Oauth::ClientLookup.resolver
    Oauth::ClientLookup.resolver = ->(_host) { addresses }
    yield
  ensure
    Oauth::ClientLookup.resolver = original
  end

  def with_public_dns(&) = with_dns("104.18.32.47", &)

  def authorize_params(**overrides)
    { response_type: "code", client_id: CLIENT_ID, redirect_uri: REDIRECT, state: "xyz",
      code_challenge: @challenge, code_challenge_method: "S256", resource: "http://www.example.com/mcp" }.merge(overrides)
  end

  def sign_in(user = @user)
    post user_session_path, params: { user: { email: user.email, password: PASSWORD } }
  end

  # Runs consent as `user` and returns the authorization code.
  def authorize!(user = @user)
    sign_in(user)
    with_public_dns { post "/oauth/authorize", params: authorize_params.merge(decision: "allow") }
    location = URI(response.location)
    assert_equal REDIRECT, "#{location.scheme}://#{location.host}#{location.path}"
    query = Rack::Utils.parse_query(location.query)
    assert_equal "xyz", query["state"]
    query.fetch("code")
  end

  def exchange(code, verifier: @verifier)
    post "/oauth/token", params: { grant_type: "authorization_code", code: code, code_verifier: verifier,
                                   client_id: CLIENT_ID, redirect_uri: REDIRECT }
    response.parsed_body
  end

  def rpc(token, method, params = {})
    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: method, params: params }.to_json,
                 headers: { "Content-Type" => "application/json", "Authorization" => "Bearer #{token}" }
    response.parsed_body
  end

  def connect!(user = @user)
    exchange(authorize!(user))
  end

  test "discovery documents point ChatGPT at the authorization server" do
    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: "initialize" }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :unauthorized
    assert_includes response.headers["WWW-Authenticate"], %(resource_metadata="http://www.example.com/.well-known/oauth-protected-resource/mcp")

    get "/.well-known/oauth-protected-resource/mcp"
    assert_equal "http://www.example.com/mcp", response.parsed_body["resource"]
    get "/.well-known/oauth-authorization-server"
    meta = response.parsed_body
    assert_equal [ "S256" ], meta["code_challenge_methods_supported"]
    assert_includes meta["scopes_supported"], "offline_access"
    assert meta["client_id_metadata_document_supported"]
  end

  test "consent requires signing in, then shows what ChatGPT can do" do
    with_public_dns { get "/oauth/authorize", params: authorize_params }
    assert_redirected_to new_user_session_path

    sign_in
    with_public_dns { get "/oauth/authorize", params: authorize_params }
    assert_response :success
    assert_includes response.body, "Connect ChatGPT"
    assert_includes response.body, "read and search what you've written"
  end

  test "a redirect_uri the client didn't list is refused without redirecting" do
    sign_in
    with_public_dns { get "/oauth/authorize", params: authorize_params(redirect_uri: "https://evil.example/cb") }
    assert_response :bad_request
    assert_includes response.body, "hasn&#39;t registered"
  end

  test "client metadata on a private address is refused" do
    sign_in
    with_dns("10.0.0.5") { get "/oauth/authorize", params: authorize_params }
    assert_response :bad_request
    assert_not OauthClient.exists?(client_id: CLIENT_ID)
  end

  test "declining sends ChatGPT back with access_denied" do
    sign_in
    with_public_dns { post "/oauth/authorize", params: authorize_params.merge(decision: "deny") }
    assert_includes response.location, "error=access_denied"
    assert_includes response.location, "state=xyz"
  end

  test "PKCE is required and the code works once" do
    sign_in
    with_public_dns { get "/oauth/authorize", params: authorize_params.except(:code_challenge) }
    assert_includes response.location, "error=invalid_request"

    code = authorize!
    assert_equal "invalid_grant", exchange(code, verifier: "wrong").fetch("error")
    tokens = exchange(code)
    assert tokens["access_token"].present?
    assert_equal "invalid_grant", exchange(code).fetch("error")
  end

  test "refresh rotates both tokens" do
    tokens = connect!
    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: tokens["refresh_token"], client_id: CLIENT_ID }
    fresh = response.parsed_body
    assert_response :success
    assert_not_equal tokens["access_token"], fresh["access_token"]

    assert_equal "unauthorized", rpc(tokens["access_token"], "ping")["error"]
    assert_equal({}, rpc(fresh["access_token"], "ping")["result"])

    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: tokens["refresh_token"], client_id: CLIENT_ID }
    assert_equal "invalid_grant", response.parsed_body["error"]
  end

  test "dynamic registration issues a public client" do
    post "/oauth/register", params: { client_name: "Some app", redirect_uris: [ "https://app.example/cb" ] }.to_json,
                            headers: { "Content-Type" => "application/json" }
    assert_response :created
    assert_equal "none", response.parsed_body["token_endpoint_auth_method"]
    assert OauthClient.find_by(client_id: response.parsed_body["client_id"]).registered?

    post "/oauth/register", params: { redirect_uris: [ "http://app.example/cb" ] }.to_json, headers: { "Content-Type" => "application/json" }
    assert_response :bad_request
  end

  test "ChatGPT reads today's open slots and fills them" do
    token = connect!["access_token"]
    assert_equal "journal", rpc(token, "initialize", protocolVersion: "2025-06-18").dig("result", "serverInfo", "name")
    tools = rpc(token, "tools/list").dig("result", "tools")
    assert_equal %w[get_todays_questions submit_todays_questions add_todays_questions get_journal_questions update_question_message list_journal_pages read_journal_pages search_journal], tools.map { |t| t["name"] }
    assert tools.first.dig("annotations", "readOnlyHint")

    data = rpc(token, "tools/call", name: "get_todays_questions", arguments: {}).dig("result", "structuredContent")
    assert_equal @user.today.iso8601, data["date"]
    assert_equal 1, data["open_slots"].size
    assert_equal User::DEFAULT_FIXED_PROMPTS, data["everyday_questions"]

    result = rpc(token, "tools/call", name: "submit_todays_questions", arguments: { questions: [ "What felt lighter today?" ] })
    assert_equal 1, result.dig("result", "structuredContent", "saved")
    prompt = @user.entries.find_by!(date: @user.today).entry_prompts.random.sole
    assert_equal [ "What felt lighter today?", "ready", "chatgpt" ], [ prompt.body, prompt.status, prompt.source ]
    assert @user.oauth_tokens.sole.last_used_at.present?
  end

  test "tool errors come back as isError results" do
    token = connect!["access_token"]
    result = rpc(token, "tools/call", name: "submit_todays_questions", arguments: { questions: "nope" })
    assert result.dig("result", "isError")
  end

  test "a token only ever reaches its own user's journal" do
    other = create_user
    other_token = connect!(other)["access_token"]
    rpc(other_token, "tools/call", name: "submit_todays_questions", arguments: { questions: [ "Theirs" ] })

    assert_not @user.entries.exists?
    assert_equal "Theirs", other.entries.sole.entry_prompts.random.sole.body

    # Their questions can't be read or changed with this user's token.
    theirs = other.entries.sole.entry_prompts.random.sole
    reset! # sign the other user out of this browser
    token = connect!["access_token"]
    days = rpc(token, "tools/call", name: "get_journal_questions", arguments: { from: @user.today.iso8601 }).dig("result", "structuredContent", "days")
    assert_not_includes days.sole["questions"].map { |q| q["question_id"] }, theirs.id
    result = rpc(token, "tools/call", name: "update_question_message", arguments: { question_id: theirs.id, message: "Mine" })["result"]
    assert result["isError"]
    assert_equal "", theirs.reload.message
  end

  test "disconnecting in settings revokes the connection" do
    token = connect!["access_token"]
    get "/api/me", as: :json
    connection = response.parsed_body["connections"].sole
    assert_equal "ChatGPT", connection["name"]

    delete "/api/connections/#{connection['id']}", as: :json
    assert_response :no_content
    assert_equal "unauthorized", rpc(token, "ping")["error"]

    other = create_user
    other_conn = OauthToken.issue!(user: other, oauth_client: OauthClient.sole, scope: "journal").first
    delete "/api/connections/#{other_conn.id}", as: :json
    assert_response :not_found
  end

  def call(token, name, arguments = {})
    rpc(token, "tools/call", name: name, arguments: arguments)["result"]
  end

  # Two days of writing, a page with nothing written, and today.
  def write_some_pages(user = @user)
    today = user.today
    old = Entries::Open.call(user: user, date: today - 3)
    old.entry_prompts.first.update!(response: "Grateful for the long walk by the river with Sam.")
    old.update!(notes: "Slept badly again.")
    Entries::Open.call(user: user, date: today - 2) # opened, never written
    yesterday = Entries::Open.call(user: user, date: today - 1)
    yesterday.entry_prompts.second.update!(response: "Tight shoulders, a bit anxious about the review.")
    [ old, yesterday ]
  end

  test "ChatGPT lists, reads and searches the user's pages" do
    old, yesterday = write_some_pages
    token = connect!["access_token"]

    list = call(token, "list_journal_pages")["structuredContent"]
    assert_equal [ yesterday.date, old.date ].map(&:iso8601), list["pages"].map { |p| p["date"] }
    assert_equal 1, list["pages"].first["answered"]

    assert_equal 1, call(token, "list_journal_pages", { "limit" => 1 })["structuredContent"]["pages"].size

    pages = call(token, "read_journal_pages", { "from" => old.date.iso8601, "to" => @user.today.iso8601 })["structuredContent"]["pages"]
    assert_equal [ old.date.iso8601, yesterday.date.iso8601 ], pages.map { |p| p["date"] }
    assert_equal [ { "question" => User::DEFAULT_FIXED_PROMPTS.first, "answer" => "Grateful for the long walk by the river with Sam." } ], pages.first["answers"]
    assert_equal "Slept badly again.", pages.first["notes"]
    assert_nil pages.second["notes"]

    empty = call(token, "read_journal_pages", { "from" => (@user.today - 2).iso8601 })["structuredContent"]
    assert_empty empty["pages"]
    assert_includes empty["note"], "didn't write"

    matches = call(token, "search_journal", { "query" => "RIVER" })["structuredContent"]["matches"]
    assert_equal 1, matches.size
    assert_equal User::DEFAULT_FIXED_PROMPTS.first, matches.first["question"]
    assert_includes matches.first["passage"], "river with Sam"

    notes = call(token, "search_journal", { "query" => "slept" })["structuredContent"]["matches"].sole
    assert notes["in_notes"]
    assert_empty call(token, "search_journal", { "query" => "100%" })["structuredContent"]["matches"]
  end

  test "reading checks its arguments" do
    token = connect!["access_token"]
    assert call(token, "read_journal_pages", { "from" => "yesterday" })["isError"]
    assert call(token, "read_journal_pages", { "from" => "2026-01-01", "to" => "2026-03-01" })["isError"]
    assert call(token, "read_journal_pages", { "from" => "2026-03-01", "to" => "2026-01-01" })["isError"]
    assert call(token, "search_journal", { "query" => "a" })["isError"]
    assert call(token, "list_journal_pages", { "limit" => 0 })["isError"]
  end

  test "reading only ever reaches the token's own user's pages" do
    other = create_user
    write_some_pages(other)
    token = connect!["access_token"]

    assert_empty call(token, "list_journal_pages")["structuredContent"]["pages"]
    assert_empty call(token, "search_journal", { "query" => "river" })["structuredContent"]["matches"]
    assert_empty call(token, "read_journal_pages", { "from" => (@user.today - 5).iso8601, "to" => @user.today.iso8601 })["structuredContent"]["pages"]
  end

  def rpc_with_meta(token, name, arguments, user_agent:)
    meta = { "openai/userAgent" => user_agent, "openai/session" => "v1/session-abc",
             "openai/subject" => "v1/subject-xyz", "openai/userLocation" => { "city" => "Springfield" } }
    rpc(token, "tools/call", name: name, arguments: arguments, _meta: meta)["result"]
  end

  test "a submission says unambiguously what was saved, and is safe to repeat" do
    token = connect!["access_token"]
    @user.prompt_templates.create!(kind: "random", body: "About rest")

    before = call(token, "get_todays_questions")["structuredContent"]
    assert_equal false, before["submitted_today"]
    assert_equal 2, before["open_slots"].size

    saved = call(token, "submit_todays_questions", questions: [ "One?", "Two?" ])
    assert_not saved["isError"]
    data = saved["structuredContent"]
    assert_equal [ "saved", @user.today.iso8601, 2, [ 1, 2 ] ], data.values_at("status", "date", "saved", "slots")
    assert_equal data, JSON.parse(saved["content"].first["text"])

    # A run that lost the reply can check what landed.
    after = call(token, "get_todays_questions")["structuredContent"]
    assert after["submitted_today"]
    assert_equal [ %w[One? chatgpt], %w[Two? chatgpt] ], after["open_slots"].map { |s| s.values_at("current_question", "written_by") }

    # Retrying replaces; an answered question is never touched.
    page = @user.entries.find_by!(date: @user.today)
    first = page.entry_prompts.random.order(:position).first
    first.update!(response: "My answer")
    again = call(token, "submit_todays_questions", questions: [ "Retry one?", "Retry two?" ])["structuredContent"]
    assert_equal [ "saved", 1, [ 1 ], [ "Retry two?" ] ], again.values_at("status", "saved", "slots", "not_saved")
    assert_equal [ "One?", "Retry one?" ], page.entry_prompts.random.order(:position).map(&:body)
    assert_equal 2, page.entry_prompts.random.count

    # A question can carry a message to read.
    with_message = call(token, "submit_todays_questions", questions: [ { question: "Rest?", message: "> Rest is part of the work." } ])["structuredContent"]
    assert_equal [ "saved", 1 ], with_message.values_at("status", "saved")
    slot = call(token, "get_todays_questions")["structuredContent"]["open_slots"].first
    assert_equal [ "Rest?", "> Rest is part of the work." ], slot.values_at("current_question", "current_message")
    assert_equal "> Rest is part of the work.", page.entry_prompts.random.order(:position).last.message
    bad = call(token, "submit_todays_questions", questions: [ { message: "No question" } ])
    assert bad["isError"]

    page.entry_prompts.random.each { |p| p.update!(response: "Answered") }
    refused = call(token, "submit_todays_questions", questions: [ "Late?" ])
    assert refused["isError"]
    assert_equal [ "not_saved", 0 ], refused["structuredContent"].values_at("status", "saved")
    assert_equal %w[Answered Answered], page.entry_prompts.random.map(&:response)
  end

  test "ChatGPT adds more questions to today's page, each with something to read" do
    token = connect!["access_token"]
    page = Entries::Open.call(user: @user, date: @user.today)
    before = page.entry_prompts.count

    added = call(token, "add_todays_questions", questions: [ "What would make tonight gentle?", { question: "Who could you call?", message: "- Your sister\n- An old friend" } ])
    assert_not added["isError"]
    data = added["structuredContent"]
    assert_equal [ "saved", @user.today.iso8601, 2 ], data.values_at("status", "date", "added")
    news = EntryPrompt.find(data["question_ids"])
    assert_equal [ "What would make tonight gentle?", "Who could you call?" ], news.map(&:body)
    assert news.all? { |p| p.custom? && p.from_chatgpt? && p.ready? }
    assert_equal [ "", "- Your sister\n- An old friend" ], news.map(&:message)
    assert_equal before + 2, page.entry_prompts.count
    assert news.first.position > page.entry_prompts.where.not(id: news.map(&:id)).maximum(:position), "at the end of the page"
    assert_not page.entry_prompts.random.from_chatgpt.exists?, "the fresh-question slots are left alone"

    # It shows on today's page, and the app says who wrote it.
    sign_in @user
    get "/api/entries/#{@user.today.iso8601}", as: :json
    shown = response.parsed_body["prompts"].find { |p| p["id"] == news.last.id }
    assert_equal [ "custom", "chatgpt", "- Your sister\n- An old friend" ], shown.values_at("kind", "source", "message")

    # A retry doesn't add copies; get_todays_questions lists what was added.
    again = call(token, "add_todays_questions", questions: [ "what would make tonight  gentle?" ])["structuredContent"]
    assert_equal [ "saved", 0, [ news.first.id ] ], again.values_at("status", "added", "already_on_the_page")
    assert_equal before + 2, page.entry_prompts.count
    listed = call(token, "get_todays_questions")["structuredContent"]["added_questions"]
    assert_equal [ [ news.first.id, "What would make tonight gentle?", nil, false ], [ news.last.id, "Who could you call?", "- Your sister\n- An old friend", false ] ],
                 listed.map { |q| q.values_at("question_id", "question", "message", "answered") }
    kinds = call(token, "get_journal_questions", from: @user.today.iso8601)["structuredContent"]["days"].sole["questions"].last(2).map { |q| q.values_at("kind", "written_by") }
    assert_equal [ %w[added chatgpt] ] * 2, kinds

    # Its message can be changed later, like any other question's.
    updated = call(token, "update_question_message", question_id: news.first.id, message: "> Slow down.")["structuredContent"]
    assert_equal "saved", updated["status"]
    assert_equal "> Slow down.", news.first.reload.message

    # The user can answer it but not rewrite ChatGPT's words.
    patch "/api/entry_prompts/#{news.first.id}", params: { entry_prompt: { response: "A bath", body: "Mine now" } }, as: :json
    assert_equal [ "A bath", "What would make tonight gentle?" ], news.first.reload.values_at(:response, :body)

    # Bad input and the daily limit.
    assert call(token, "add_todays_questions", questions: [])["isError"]
    assert call(token, "add_todays_questions", questions: [ { message: "No question" } ])["isError"]
    assert call(token, "add_todays_questions", questions: (1..6).map { |i| "Q#{i}?" })["isError"], "at most five at a time"
    call(token, "add_todays_questions", questions: (3..9).first(5).map { |i| "Number #{i}?" })
    call(token, "add_todays_questions", questions: [ "Number 8?", "Number 9?" ])
    full = call(token, "add_todays_questions", questions: [ "Number 10?", "Number 11?" ])
    assert_equal [ "saved", 1, [ "Number 11?" ] ], full["structuredContent"].values_at("status", "added", "not_saved")
    refused = call(token, "add_todays_questions", questions: [ "Number 12?" ])
    assert refused["isError"]
    assert_equal [ "not_saved", 0 ], refused["structuredContent"].values_at("status", "added")
    assert_equal Prompts::Add::MAX_PER_DAY, page.entry_prompts.custom.from_chatgpt.count
  end

  test "added questions only ever reach the token's own journal" do
    other = create_user
    call(connect!(other)["access_token"], "add_todays_questions", questions: [ "Theirs?" ])
    assert_not @user.entries.exists?
    assert_equal "Theirs?", other.entries.sole.entry_prompts.custom.sole.body
  end

  test "a server error comes back as JSON-RPC, says nothing was saved, and changes nothing" do
    token = connect!["access_token"]
    call(token, "get_todays_questions")
    original = Prompts::Submit.method(:call)
    Prompts::Submit.define_singleton_method(:call) { |**| raise ActiveRecord::ConnectionTimeoutError, "boom" }
    result = call(token, "submit_todays_questions", questions: [ "One?" ])
    assert result["isError"]
    assert_equal "not_saved", result.dig("structuredContent", "status")
    assert_includes result["content"].first["text"], "safe to try again"
    assert_not @user.entries.sole.entry_prompts.random.from_chatgpt.ready.exists?
    assert_equal [ "error", "ActiveRecord::ConnectionTimeoutError" ], ConnectorEvent.where(kind: "mcp").last.then { |e| [ e.outcome, e.detail["failure"] ] }
  ensure
    Prompts::Submit.define_singleton_method(:call, original) if original
  end

  test "every connector request leaves a trail without content, location or credentials" do
    tokens = connect!
    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: tokens["refresh_token"], client_id: CLIENT_ID }
    fresh = response.parsed_body["access_token"]
    post "/oauth/token", params: { grant_type: "refresh_token", refresh_token: tokens["refresh_token"], client_id: CLIENT_ID }

    rpc_with_meta(fresh, "get_todays_questions", {}, user_agent: "")
    rpc_with_meta(fresh, "submit_todays_questions", { questions: [ "A very private question?" ] }, user_agent: "ChatGPT/1.2026.335 (iOS 27.0.1; iPhone17,1; build 1)")
    rpc(tokens["access_token"], "ping")
    rpc("never-issued", "ping")

    events = ConnectorEvent.order(:id).map { |e| [ e.kind, e.name, e.outcome ] }
    assert_equal [
      %w[oauth authorization_code ok],
      %w[oauth refresh_token ok],
      [ "oauth", "refresh_token", "invalid_grant" ],
      %w[mcp get_todays_questions ok],
      %w[mcp submit_todays_questions ok],
      %w[auth POST unknown_token], # rotated away by the refresh
      %w[auth POST unknown_token]
    ], events

    stale = ConnectorEvent.where(kind: "oauth", outcome: "invalid_grant").sole
    assert_equal "unknown_or_already_rotated", stale.detail["reason"]
    get_event, submit_event = ConnectorEvent.where(kind: "mcp").order(:id).to_a
    assert_equal [ "unattended", 1 ], get_event.detail.values_at("origin", "open_slots")
    assert_equal [ "device", "ChatGPT/1.2026.335 (iOS 27.0.1", 1, 1 ], submit_event.detail.values_at("origin", "app", "submitted", "saved")
    assert_equal get_event.detail["session"], submit_event.detail["session"]
    assert_equal @user.oauth_tokens.sole.id, submit_event.oauth_token_id

    stored = ConnectorEvent.all.map { |e| e.attributes.to_json }.join
    [ "A very private question?", "Springfield", "v1/session-abc", tokens["refresh_token"], fresh ].each do |secret|
      assert_not_includes stored, secret
    end
  end

  test "request logs leave out tool arguments, location and authorization codes" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("code" => "abc", "code_verifier" => "v",
                             "params" => { "arguments" => { "questions" => [ "Private?" ] }, "_meta" => { "openai/userLocation" => { "city" => "X" } } })
    assert_equal "[FILTERED]", filtered["code"]
    assert_equal "[FILTERED]", filtered["code_verifier"]
    assert_equal "[FILTERED]", filtered.dig("params", "arguments")
    assert_equal "[FILTERED]", filtered.dig("params", "_meta")
  end

  test "a refused token is recorded with the reason" do
    token = connect!["access_token"]
    travel(OauthToken::ACCESS_TTL + 1.minute) { rpc(token, "ping") }
    @user.oauth_tokens.sole.revoke!
    rpc(token, "ping")
    assert_equal %w[access_token_expired revoked_token], ConnectorEvent.where(kind: "auth").order(:id).pluck(:outcome)
  end

  test "old connector events are pruned" do
    old = ConnectorEvent.create!(kind: "mcp", outcome: "ok", created_at: 91.days.ago)
    kept = ConnectorEvent.create!(kind: "mcp", outcome: "ok", created_at: 1.day.ago)
    ConnectorEvent.prune
    assert_equal [ kept ], ConnectorEvent.all.to_a
    assert_not ConnectorEvent.exists?(old.id)
  end
end
