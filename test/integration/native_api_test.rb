require "test_helper"

# The native iOS app: bearer-token sign in, then the same JSON API as the web
# app, with no cookie and no CSRF token.
class NativeApiTest < ActionDispatch::IntegrationTest
  IOS_AGENT = "Journal/1 CFNetwork/3860.100.1 Darwin/25.0.0".freeze

  setup { @user = create_user }

  def sign_in_token(email: @user.email, password: PASSWORD)
    post "/api/session", params: { email: email, password: password, device_name: "iPhone" }, as: :json, headers: { "User-Agent" => IOS_AGENT }
    response.parsed_body["token"]
  end

  def auth(token)
    { "Authorization" => "Bearer #{token}", "User-Agent" => IOS_AGENT }
  end

  test "signing in returns a token for this device, and the API accepts it" do
    token = sign_in_token
    assert_response :created
    assert token.present?
    assert_equal "iPhone", @user.api_tokens.sole.name
    assert_not_equal token, @user.api_tokens.sole.token_digest, "only a digest is stored"

    get "/api/me", headers: auth(token), as: :json
    assert_response :success
    assert_equal @user.email, response.parsed_body["email"]
    assert_nil response.parsed_body["csrf_token"]
    assert_nil response.headers["Set-Cookie"].to_s[/_journal_session|remember_user_token/], "no session is started"
  end

  test "writes need no CSRF token with a bearer token" do
    token = sign_in_token
    today = @user.today.iso8601
    get "/api/entries/#{today}", headers: auth(token), as: :json
    prompt_id = response.parsed_body["prompts"].first["id"]

    patch "/api/entry_prompts/#{prompt_id}", params: { entry_prompt: { response: "From my phone" } }, headers: auth(token), as: :json
    assert_response :success
    assert_equal "From my phone", EntryPrompt.find(prompt_id).response
  end

  test "a wrong password is refused with a message" do
    assert_nil sign_in_token(password: "nope-nope")
    assert_response :unauthorized
    assert_equal "That email and password don't match.", response.parsed_body["message"]
    assert_empty @user.api_tokens
  end

  test "an unknown or signed-out token is refused" do
    get "/api/me", headers: auth("made-up"), as: :json
    assert_response :unauthorized

    token = sign_in_token
    delete "/api/session", headers: auth(token), as: :json
    assert_response :no_content
    assert_empty @user.api_tokens.reload

    get "/api/me", headers: auth(token), as: :json
    assert_response :unauthorized
  end

  test "a token only reaches its own user's records" do
    other = create_user
    entry = Entries::Open.call(user: other, date: other.today)
    token = sign_in_token

    patch "/api/entry_prompts/#{entry.entry_prompts.first.id}", params: { entry_prompt: { response: "x" } }, headers: auth(token), as: :json
    assert_response :not_found
  end

  test "a create sent again with the same idempotency key is answered, not repeated" do
    token = sign_in_token
    today = @user.today.iso8601
    get "/api/entries/#{today}", headers: auth(token), as: :json
    key = { "Idempotency-Key" => "3f1c0b7e-offline-1" }

    post "/api/entries/#{today}/prompts", params: { entry_prompt: { body: "Made offline?" } }, headers: auth(token).merge(key), as: :json
    assert_response :created
    first = response.parsed_body
    assert_no_difference -> { EntryPrompt.count } do
      post "/api/entries/#{today}/prompts", params: { entry_prompt: { body: "Made offline?" } }, headers: auth(token).merge(key), as: :json
    end
    assert_response :created
    assert_equal first, response.parsed_body
    assert_equal "true", response.headers["Idempotent-Replay"]

    # A new key is a new request; another user's key is theirs alone.
    assert_difference -> { EntryPrompt.count }, 1 do
      post "/api/entries/#{today}/prompts", params: { entry_prompt: { body: "Another" } }, headers: auth(token).merge("Idempotency-Key" => "3f1c0b7e-offline-2"), as: :json
    end
    other = create_user
    other_token = sign_in_token(email: other.email)
    get "/api/entries/#{other.today.iso8601}", headers: auth(other_token), as: :json
    assert_difference -> { other.entries.sole.entry_prompts.count }, 1 do
      post "/api/entries/#{other.today.iso8601}/prompts", params: { entry_prompt: { body: "Theirs" } }, headers: auth(other_token).merge(key), as: :json
    end

    # A failure isn't remembered, so it can be retried.
    post "/api/entries/2999-01-01/prompts", params: { entry_prompt: { body: "x" } }, headers: auth(token).merge("Idempotency-Key" => "k3"), as: :json
    assert_not @user.api_idempotency_keys.exists?(key: "k3")

    travel ApiIdempotencyKey::RETENTION + 1.day do
      ApiIdempotencyKey.prune
      assert_not ApiIdempotencyKey.exists?
    end
  end

  test "pages say which Settings question and renewal each row came from" do
    token = sign_in_token
    @user.renewals.create!(name: "Walk outside", starts_on: @user.today)
    get "/api/entries/#{@user.today.iso8601}", headers: auth(token), as: :json
    page = response.parsed_body
    assert_equal @user.prompt_templates.usable.order(:kind, :position).pluck(:id).sort, page["prompts"].map { |p| p["template_id"] }.sort
    assert_equal @user.renewals.pluck(:id), page["renewals"].map { |r| r["renewal_id"] }
  end

  test "deleting the user deletes their tokens" do
    sign_in_token
    assert_difference -> { ApiToken.count }, -1 do
      @user.destroy!
    end
  end

  test "the apple-app-site-association file names the app for password autofill" do
    get "/.well-known/apple-app-site-association"
    assert_response :success
    assert_equal [ "G6E8DB25NV.com.giantcola.journal" ], response.parsed_body.dig("webcredentials", "apps")
  end
end
