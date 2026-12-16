require "test_helper"

class ApiTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user
    @today = @user.today
    sign_in_as(@user)
  end

  test "the API requires a signed-in user" do
    delete destroy_user_session_path
    get "/api/me", as: :json
    assert_response :unauthorized
  end

  test "the app shell requires sign in" do
    delete destroy_user_session_path
    get "/history"
    assert_redirected_to new_user_session_path
  end

  test "today's page is laid out on first open" do
    get "/api/entries/#{@today.iso8601}", as: :json
    assert_response :success
    body = response.parsed_body
    assert_equal @today.iso8601, body["date"]
    assert_equal %w[fixed fixed random], body["prompts"].map { |p| p["kind"] }
  end

  test "a past day without a page is 404 until started" do
    day = (@today - 3).iso8601
    get "/api/entries/#{day}", as: :json
    assert_response :not_found

    post "/api/entries/#{day}", as: :json
    assert_response :created
    get "/api/entries/#{day}", as: :json
    assert_response :success
  end

  test "future days are refused" do
    day = (@today + 2).iso8601
    get "/api/entries/#{day}", as: :json
    assert_response :unprocessable_content
    post "/api/entries/#{day}", as: :json
    assert_response :unprocessable_content
  end

  test "saves notes and responses, including on past pages" do
    entry = Entries::Open.call(user: @user, date: @today - 10)
    prompt = entry.entry_prompts.first

    patch "/api/entries/#{entry.date.iso8601}", params: { entry: { notes: "Late thoughts" } }, as: :json
    assert_response :success
    patch "/api/entry_prompts/#{prompt.id}", params: { entry_prompt: { response: "Edited later", body: "Hacked" } }, as: :json
    assert_response :success

    assert_equal "Late thoughts", entry.reload.notes
    assert_equal "Edited later", prompt.reload.response
    assert_not_equal "Hacked", prompt.body, "template prompts' text can't be edited"
  end

  test "an answer is marked done, keeps its first time, and erasing it undoes it" do
    entry = Entries::Open.call(user: @user, date: @today)
    prompt = entry.entry_prompts.first

    patch "/api/entry_prompts/#{prompt.id}", params: { entry_prompt: { done: true } }, as: :json
    assert_equal false, response.parsed_body["done"], "an empty answer can't be done"

    patch "/api/entry_prompts/#{prompt.id}", params: { entry_prompt: { response: "Tired but okay today", done: true } }, as: :json
    assert_response :success
    assert response.parsed_body["done"]
    first = prompt.reload.completed_at
    assert first

    get "/api/entries/#{@today.iso8601}", as: :json
    shown = response.parsed_body["prompts"].find { |p| p["id"] == prompt.id }
    assert shown["done"]
    assert shown["completed_at"]

    travel 1.minute do
      patch "/api/entry_prompts/#{prompt.id}", params: { entry_prompt: { response: "Tired but okay today, really", done: true } }, as: :json
    end
    assert_equal first, prompt.reload.completed_at

    patch "/api/entry_prompts/#{prompt.id}", params: { entry_prompt: { response: "  " } }, as: :json
    assert_not prompt.reload.done?
  end

  test "ad-hoc prompts can be added, rewritten, and removed" do
    entry = Entries::Open.call(user: @user, date: @today)
    post "/api/entries/#{@today.iso8601}/prompts", params: { entry_prompt: { body: "" } }, as: :json
    assert_response :created
    id = response.parsed_body["id"]
    assert_equal "custom", response.parsed_body["kind"]
    assert_equal entry.entry_prompts.maximum(:position), response.parsed_body["position"]

    patch "/api/entry_prompts/#{id}", params: { entry_prompt: { body: "Why did today feel long?" } }, as: :json
    assert_equal "Why did today feel long?", EntryPrompt.find(id).body

    delete "/api/entry_prompts/#{id}", as: :json
    assert_response :no_content
    assert_not EntryPrompt.exists?(id)
  end

  test "regenerate re-queues an AI prompt" do
    entry = Entries::Open.call(user: @user, date: @today)
    prompt = entry.entry_prompts.random.first
    prompt.update!(status: "ready", body: "Old")

    assert_enqueued_with(job: GenerateEntryPromptsJob, args: [ entry.id, [ prompt.id ] ]) do
      post "/api/entry_prompts/#{prompt.id}/regenerate", as: :json
    end
    assert_response :success
    assert prompt.reload.pending?

    post "/api/entry_prompts/#{entry.entry_prompts.fixed.first.id}/regenerate", as: :json
    assert_response :unprocessable_content
  end

  test "another user's pages and prompts are not reachable" do
    other = create_user
    entry = Entries::Open.call(user: other, date: other.today)

    patch "/api/entry_prompts/#{entry.entry_prompts.first.id}", params: { entry_prompt: { response: "x" } }, as: :json
    assert_response :not_found
    delete "/api/entry_prompts/#{entry.entry_prompts.first.id}", as: :json
    assert_response :not_found
    patch "/api/prompt_templates/#{other.prompt_templates.first.id}", params: { prompt_template: { body: "x" } }, as: :json
    assert_response :not_found
    assert_equal "", entry.entry_prompts.first.reload.response
  end

  test "history lists pages newest first with a summary" do
    older = Entries::Open.call(user: @user, date: @today - 2)
    older.entry_prompts.first.update!(response: "Three little words")
    Entries::Open.call(user: @user, date: @today - 1)

    get "/api/entries", as: :json
    rows = response.parsed_body["entries"]
    assert_equal [ (@today - 1).iso8601, (@today - 2).iso8601 ], rows.map { |r| r["date"] }
    assert_equal 1, rows.last["answered"]
    assert_equal 3, rows.last["words"]
    assert_equal "Three little words", rows.last["excerpt"]

    get "/api/entries", params: { before: (@today - 1).iso8601 }, as: :json
    assert_equal [ (@today - 2).iso8601 ], response.parsed_body["entries"].map { |r| r["date"] }
  end

  test "prompt templates can be managed and reordered" do
    post "/api/prompt_templates", params: { prompt_template: { kind: "fixed", body: "New one" } }, as: :json
    assert_response :created
    created = response.parsed_body["id"]

    fixed_ids = @user.prompt_templates.fixed.pluck(:id)
    post "/api/prompt_templates/reorder", params: { ids: fixed_ids.reverse }, as: :json
    assert_equal fixed_ids.reverse, @user.prompt_templates.fixed.pluck(:id)

    patch "/api/prompt_templates/#{created}", params: { prompt_template: { body: "Renamed" } }, as: :json
    assert_equal "Renamed", PromptTemplate.find(created).body

    delete "/api/prompt_templates/#{created}", as: :json
    assert_response :no_content
  end

  test "me updates time zone and personal context" do
    patch "/api/me", params: { user: { time_zone: "Europe/London", personal_context: "Moving house" } }, as: :json
    assert_response :success
    assert_equal "Europe/London", @user.reload.time_zone
    assert_equal "Moving house", @user.personal_context

    patch "/api/me", params: { user: { time_zone: "Nope/Nowhere" } }, as: :json
    assert_response :unprocessable_content
  end

  private

  def sign_in_as(user)
    post user_session_path, params: { user: { email: user.email, password: PASSWORD } }
    assert_response :redirect
  end

  test "choosing ChatGPT to write fresh questions, and switching back" do
    patch "/api/me", params: { user: { fresh_question_source: "chatgpt" } }, as: :json
    assert_response :success
    assert_equal "chatgpt", response.parsed_body["fresh_question_source"]
    assert_equal "http://www.example.com/mcp", response.parsed_body["mcp_url"]

    patch "/api/me", params: { user: { fresh_question_source: "nobody" } }, as: :json
    assert_response :unprocessable_content
  end

  test "switching back to the app writes questions still waiting for ChatGPT" do
    @user.update!(fresh_question_source: "chatgpt")
    entry = Entries::Open.call(user: @user, date: @today)
    entry.entry_prompts.random.update_all(status: "pending", source: "chatgpt")

    assert_enqueued_with(job: GenerateEntryPromptsJob) do
      patch "/api/me", params: { user: { fresh_question_source: "app" } }, as: :json
    end
  end

  test "renewals: set up in Settings, ticked off on the page, undone" do
    post "/api/renewals", params: { renewal: { name: "Walk outside" } }, as: :json
    assert_response :created
    post "/api/renewals", params: { renewal: { name: "Call someone", every_n_days: 3 } }, as: :json
    call = response.parsed_body
    assert_equal 3, call["upcoming"].size

    get "/api/renewals", as: :json
    assert_equal [ "Walk outside", "Call someone" ], response.parsed_body["renewals"].map { |r| r["name"] }

    get "/api/entries/#{@today.iso8601}", as: :json
    walk = response.parsed_body["renewals"].find { |r| r["name"] == "Walk outside" }
    assert_equal false, walk["done"]

    patch "/api/entry_renewals/#{walk["id"]}", params: { entry_renewal: { done: true } }, as: :json
    assert_response :success
    assert response.parsed_body["done"]
    assert response.parsed_body["completed_at"]

    patch "/api/entry_renewals/#{walk["id"]}", params: { entry_renewal: { done: false } }, as: :json
    assert_equal false, response.parsed_body["done"]

    patch "/api/renewals/#{call["id"]}", params: { renewal: { every_n_days: 99 } }, as: :json
    assert_response :unprocessable_content

    delete "/api/renewals/#{call["id"]}", as: :json
    assert_response :no_content
  end

  test "renewals: ideas set in Settings, one given on the page" do
    post "/api/renewals", params: { renewal: { name: "Active grieving" } }, as: :json
    renewal = response.parsed_body
    assert_equal [], renewal["inspirations"]

    patch "/api/renewals/#{renewal["id"]}", params: { renewal: { inspirations: [ "Look through old photos", "" ] } }, as: :json
    assert_response :success
    assert_equal [ "Look through old photos", "" ], response.parsed_body["inspirations"]

    get "/api/entries/#{@today.iso8601}", as: :json
    assert_equal "Look through old photos", response.parsed_body["renewals"].first["inspiration"]

    patch "/api/renewals/#{renewal["id"]}", params: { renewal: { inspirations: [] } }, as: :json
    assert_equal [], response.parsed_body["inspirations"]
    get "/api/entries/#{@today.iso8601}", as: :json
    assert_nil response.parsed_body["renewals"].first["inspiration"]

    patch "/api/renewals/#{renewal["id"]}", params: { renewal: { inspirations: [ "x" * 1001 ] } }, as: :json
    assert_response :unprocessable_content
  end

  test "renewals: a message set in Settings comes with today's row, and past pages keep theirs" do
    renewal = @user.renewals.create!(name: "Read my mantras")
    assert_equal "", (get("/api/renewals", as: :json) && response.parsed_body["renewals"].first["message"])

    patch "/api/renewals/#{renewal.id}", params: { renewal: { message: "- I am allowed to rest." } }, as: :json
    assert_response :success
    assert_equal "- I am allowed to rest.", response.parsed_body["message"]
    get "/api/entries/#{@today.iso8601}", as: :json
    assert_equal "- I am allowed to rest.", response.parsed_body["renewals"].first["message"]

    patch "/api/renewals/#{renewal.id}", params: { renewal: { message: "" } }, as: :json
    get "/api/entries/#{@today.iso8601}", as: :json
    assert_nil response.parsed_body["renewals"].first["message"]

    patch "/api/renewals/#{renewal.id}", params: { renewal: { message: "x" * 20_001 } }, as: :json
    assert_response :unprocessable_content
  end

  test "questions: a message set in Settings reaches today's page; past pages keep theirs" do
    template = @user.prompt_templates.fixed.order(:position).first
    yesterday = Entries::Open.call(user: @user, date: @today - 1)
    get "/api/entries/#{@today.iso8601}", as: :json
    assert_nil response.parsed_body["prompts"].first["message"]

    patch "/api/prompt_templates/#{template.id}", params: { prompt_template: { message: "# Notice\n- Your breath" } }, as: :json
    assert_response :success
    assert_equal "# Notice\n- Your breath", response.parsed_body["message"]
    get "/api/prompt_templates", as: :json
    assert_equal "# Notice\n- Your breath", response.parsed_body["prompt_templates"].find { |t| t["id"] == template.id }["message"]

    get "/api/entries/#{@today.iso8601}", as: :json
    today = response.parsed_body["prompts"]
    assert_equal "# Notice\n- Your breath", today.first["message"]
    assert_nil today.second["message"], "only that question's"
    assert_equal "", yesterday.entry_prompts.find_by(prompt_template: template).message

    # A new page copies it on.
    assert_equal "# Notice\n- Your breath", Entries::Open.call(user: @user, date: @today + 1).entry_prompts.find_by(prompt_template: template).message

    patch "/api/prompt_templates/#{template.id}", params: { prompt_template: { message: "x" * 20_001 } }, as: :json
    assert_response :unprocessable_content
  end

  test "asking for a different question clears the old one's message" do
    page = Entries::Open.call(user: @user, date: @today)
    fresh = page.entry_prompts.random.first
    fresh.update!(status: "ready", body: "Old?", message: "About the old one")
    post "/api/entry_prompts/#{fresh.id}/regenerate", as: :json
    assert_response :success
    assert_equal "", fresh.reload.message
  end

  test "another user's renewals are not reachable" do
    other = create_user
    renewal = other.renewals.create!(name: "Theirs")
    row = Entries::Open.call(user: other, date: other.today).entry_renewals.first

    patch "/api/renewals/#{renewal.id}", params: { renewal: { name: "Mine now" } }, as: :json
    assert_response :not_found
    delete "/api/renewals/#{renewal.id}", as: :json
    assert_response :not_found
    patch "/api/entry_renewals/#{row.id}", params: { entry_renewal: { done: true } }, as: :json
    assert_response :not_found
    assert_not row.reload.done?
    get "/api/renewals", as: :json
    assert_empty response.parsed_body["renewals"]
  end
end
