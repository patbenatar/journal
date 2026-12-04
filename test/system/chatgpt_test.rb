require "application_system_test_case"

class ChatgptTest < ApplicationSystemTestCase
  # Before ChatGPT's deadline. Headless Chromium reports UTC, and the app syncs
  # the account to the browser's zone, so pin both to a UTC morning today.
  setup { travel_to Time.now.utc.change(hour: User::CHATGPT_DEADLINE_HOUR - 3) }

  def create_user(**attrs) = super(time_zone: "UTC", **attrs)

  test "choosing ChatGPT shows how to connect it, and disconnecting" do
    user = create_user
    client = OauthClient.create!(client_id: "https://chatgpt.com/oauth/client.json", name: "ChatGPT",
                                 redirect_uris: [ "https://chatgpt.com/cb" ], fetched_at: Time.current)
    sign_in_as(user)
    click_on "Settings"

    choose "Your ChatGPT"
    assert_selector "[data-testid=chatgpt-setup]"
    assert_selector "[data-testid=mcp-url]", text: %r{/mcp\z}
    assert_selector "[data-testid=not-connected]"
    assert_equal "chatgpt", user.reload.fresh_question_source

    OauthToken.issue!(user: user, oauth_client: client, scope: "journal")
    visit "/settings"
    within("[data-testid=connections]") { assert_text "ChatGPT" }
    accept_confirm { click_on "Disconnect" }
    assert_selector "[data-testid=not-connected]"
    assert_equal 0, user.oauth_tokens.active.count

    choose "This app"
    assert_no_selector "[data-testid=chatgpt-setup]"
  end

  test "a question waiting for ChatGPT appears once it's written" do
    user = create_user(fresh_question_source: "chatgpt")
    entry = Entries::Open.call(user: user, date: user.today)
    entry.entry_prompts.random.update_all(status: "pending", source: "chatgpt", body: "")
    sign_in_as(user)

    assert_selector "[data-testid=prompt-card][data-kind=random][data-state=stacked]", text: "ChatGPT hasn't written this one yet."
    open_card "[data-testid=prompt-card][data-kind=random]"
    assert_selector "[data-testid=prompt-waiting]", text: "ChatGPT hasn't written this one yet."
    Prompts::Submit.call(user: user, questions: [ "What would rest look like today?" ])
    visit "/"
    open_card "[data-testid=prompt-card][data-kind=random]"
    within "[data-testid=prompt-card][data-kind=random]" do
      assert_text "Written for you by ChatGPT"
      assert_text "What would rest look like today?"
    end
  end

  test "not waiting for ChatGPT writes a question now" do
    user = create_user(fresh_question_source: "chatgpt")
    entry = Entries::Open.call(user: user, date: user.today)
    entry.entry_prompts.random.update_all(status: "pending", source: "chatgpt", body: "")
    sign_in_as(user)

    open_card "[data-testid=prompt-card][data-kind=random]"
    within("[data-testid=prompt-card][data-kind=random]") { click_on "Prompt options" }
    find("[data-testid=write-now]").click
    within "[data-testid=prompt-card][data-kind=random]" do
      assert_selector "[data-testid=prompt-body]"
      assert_text "Written for you today"
    end
  end
end
