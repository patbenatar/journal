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
