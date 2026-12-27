require "test_helper"

# Pausing a question or renewal for a few days (Settings): today's page leaves
# it out until the pause ends, unless it was already answered or done; past
# pages and ChatGPT still see it.
class PauseTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @today = @user.today
    @user.renewals.create!(name: "Walk outside")
    sign_in_as(@user)
  end

  def sign_in_as(user)
    post user_session_path, params: { user: { email: user.email, password: PASSWORD } }
    assert_response :redirect
  end

  def page
    get "/api/entries/#{@today.iso8601}", as: :json
    assert_response :success
    response.parsed_body
  end

  def template(body) = @user.prompt_templates.find_by!(body: body)

  test "a paused question leaves today's page, says until when, and comes back when cleared" do
    question = page["prompts"].first
    body = question["body"]
    id = template(body).id

    patch "/api/prompt_templates/#{id}", params: { prompt_template: { paused_until: (@today + 3).iso8601 } }, as: :json
    assert_response :success
    assert_equal (@today + 3).iso8601, response.parsed_body["paused_until"]
    assert_not_includes page["prompts"].map { |p| p["body"] }, body, "hidden from today"

    get "/api/prompt_templates", as: :json
    assert_equal (@today + 3).iso8601, response.parsed_body["prompt_templates"].find { |t| t["id"] == id }["paused_until"]

    patch "/api/prompt_templates/#{id}", params: { prompt_template: { paused_until: nil } }, as: :json
    assert_nil response.parsed_body["paused_until"]
    assert_equal question["id"], page["prompts"].first["id"], "back on today's page at once, the same card"
  end

  test "an answered question stays, and so do past pages and tomorrow's" do
    past = Entries::Open.call(user: @user, date: @today - 2)
    prompts = page["prompts"]
    answered, other = prompts.first(2)
    patch "/api/entry_prompts/#{answered["id"]}", params: { entry_prompt: { response: "Some words already" } }, as: :json
    [ answered, other ].each do |p|
      template(p["body"]).update!(paused_until: @today + 1)
    end

    assert_equal [ answered["id"], *prompts.drop(2).map { |p| p["id"] } ], page["prompts"].map { |p| p["id"] }

    get "/api/entries/#{past.date.iso8601}", as: :json
    assert_equal past.entry_prompts.size, response.parsed_body["prompts"].size, "past pages keep everything"

    travel 1.day do
      tomorrow = @user.today
      get "/api/entries/#{tomorrow.iso8601}", as: :json
      assert_includes response.parsed_body["prompts"].map { |p| p["body"] }, other["body"], "back the day the pause ends"
      get "/api/prompt_templates", as: :json
      assert response.parsed_body["prompt_templates"].all? { |t| t["paused_until"].nil? }, "an ended pause isn't shown"
    end
  end

  test "a paused renewal leaves today's page unless it's done" do
    renewal = @user.renewals.first
    row = page["renewals"].first
    patch "/api/renewals/#{renewal.id}", params: { renewal: { paused_until: (@today + 2).iso8601 } }, as: :json
    assert_equal (@today + 2).iso8601, response.parsed_body["paused_until"]
    assert_empty page["renewals"]

    @user.entries.find_by!(date: @today).entry_renewals.first.update!(completed_at: Time.current)
    assert_equal [ row["id"] ], page["renewals"].map { |r| r["id"] }, "a finished one stays"
  end

  test "a pause is at most 60 days, and one already over just isn't a pause" do
    id = @user.prompt_templates.first.id
    patch "/api/prompt_templates/#{id}", params: { prompt_template: { paused_until: (@today + 61).iso8601 } }, as: :json
    assert_response :unprocessable_content

    # (Sent late from a phone that was offline.)
    patch "/api/renewals/#{@user.renewals.first.id}", params: { renewal: { paused_until: (@today - 1).iso8601 } }, as: :json
    assert_response :success
    assert_nil response.parsed_body["paused_until"]
    assert_equal 1, page["renewals"].size
  end

  test "another user's question or renewal can't be paused" do
    other = create_user
    patch "/api/prompt_templates/#{other.prompt_templates.first.id}", params: { prompt_template: { paused_until: (@today + 1).iso8601 } }, as: :json
    assert_response :not_found
    patch "/api/renewals/#{other.renewals.create!(name: "Theirs").id}", params: { renewal: { paused_until: (@today + 1).iso8601 } }, as: :json
    assert_response :not_found
  end
end
