require "application_system_test_case"

class JournalTest < ApplicationSystemTestCase
  test "signing up lands on today's page with prompts ready to answer" do
    visit new_user_registration_path
    fill_in "Email", with: "new@example.com"
    fill_in "Password", with: PASSWORD
    fill_in "Password confirmation", with: PASSWORD
    click_on "Create account"

    assert_selector "[data-testid=day-page]"
    assert_text "What am I grateful for today?"
    # The AI prompt is generated (fallback list in tests) and shown.
    open_card "[data-testid=prompt-card][data-kind=random]"
    within "[data-testid=prompt-card][data-kind=random]" do
      assert_selector "[data-testid=prompt-body]"
      assert_selector "[data-testid=prompt-response]"
    end
  end

  test "responses and general thoughts autosave without a save button" do
    user = create_user
    sign_in_as(user)

    first("[data-testid=prompt-response]").fill_in(with: "Morning light")
    open_card "[data-testid=notes-card]"
    find("[data-testid=notes]").fill_in(with: "A slow, good day")
    assert_saved
    assert_no_button "Save"

    visit "/"
    find("[data-testid=toggle-view]").click
    assert_field "General thoughts", with: "A slow, good day"
    assert_equal "Morning light", first("[data-testid=prompt-response]").value
    assert_equal "Morning light", user.entries.first.entry_prompts.first.response
  end

  test "adding an ad-hoc prompt for the day" do
    sign_in_as(create_user)
    find("[data-testid=add-prompt]").click

    within all("[data-testid=prompt-card][data-kind=custom]").last do
      fill_in "Prompt", with: "What surprised me?"
      fill_in "Response to: your prompt", with: "The weather"
    end
    assert_saved

    visit "/"
    open_card "[data-testid=prompt-card][data-kind=custom]"
    assert_field "Prompt", with: "What surprised me?"
  end

  test "removing a prompt from today's page" do
    sign_in_as(create_user)
    within("[data-testid=prompt-card][data-state=open]") { click_on "Prompt options" }
    find("[data-testid=remove-prompt]").click

    assert_no_text "What am I grateful for today?"
    visit "/"
    assert_selector "[data-testid=day-page]"
    assert_no_text "What am I grateful for today?"
  end

  test "past pages can be opened from history and edited" do
    user = create_user
    entry = Entries::Open.call(user: user, date: user.today - 2)
    entry.update!(notes: "Back then")
    sign_in_as(user)

    go_to "Past days"
    find("[data-testid=history-row]", text: "Back then").click
    assert_current_path "/day/#{entry.date.iso8601}"
    open_card "[data-testid=notes-card]"
    find("[data-testid=notes]").fill_in(with: "Back then, revisited")
    assert_saved

    assert_equal "Back then, revisited", entry.reload.notes
  end

  test "a missing past day can be started" do
    user = create_user
    sign_in_as(user)
    visit "/day/#{(user.today - 1).iso8601}"

    assert_text "You didn't write on this day."
    click_on "Start a page"
    assert_selector "[data-testid=day-page]"
    assert user.entries.exists?(date: user.today - 1)
  end

  test "daily prompts set up in settings appear on new pages" do
    user = create_user
    sign_in_as(user)
    go_to "Settings"

    # A new question opens on its own page, ready for its words.
    rows = all("[data-testid=fixed-templates] [data-testid=template-row]").count
    find("[data-testid=add-fixed]").click
    assert_selector "[data-testid=setting-kind]", text: "Question for every day"
    assert_equal "Daily question", page.evaluate_script("document.activeElement.getAttribute('aria-label')")
    fill_in "Daily question", with: "What did I learn today?"
    back_to_settings
    assert_selector "[data-testid=fixed-templates] [data-testid=template-row]", count: rows + 1
    assert_selector "[data-testid=fixed-templates] [data-testid=template-row]", text: "What did I learn today?"
    find("[data-testid=personal-context]").fill_in(with: "Starting a new job")
    assert_saved

    assert_equal "Starting a new job", user.reload.personal_context
    page_for_yesterday = Entries::Open.call(user: user, date: user.today - 1)
    assert_includes page_for_yesterday.entry_prompts.map(&:body), "What did I learn today?"
  end

  test "a question added in settings joins today's page to answer straight away" do
    user = create_user
    sign_in_as(user)
    assert_selector "[data-testid=prompt-card]", count: 3
    go_to "Settings"

    find("[data-testid=add-fixed]").click
    fill_in "Daily question", with: "What did I learn today?"
    assert_saved

    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 4
    assert_equal "What did I learn today?", all("[data-testid=prompt-card]").last.text[/What did I learn today\?/]
    find("[data-testid=prompt-card]", text: "What did I learn today?").click
    within("[data-testid=prompt-card][data-state=open]", text: "What did I learn today?") do
      find("textarea").fill_in(with: "That rest counts too.")
    end
    assert_saved
    assert_equal "That rest counts too.", user.entries.find_by(date: user.today).entry_prompts.find_by(body: "What did I learn today?").response
  end

  test "one question is open at a time; opening another keeps the order and puts the cursor in it" do
    sign_in_as(create_user)

    # Opens on the first unanswered question; the others are stacked.
    assert_selector "[data-testid=prompt-card][data-state=open]", count: 1
    assert_selector "[data-testid=prompt-card][data-state=open]", text: "What am I grateful for today?"
    assert_selector "[data-testid=notes-card][data-state=stacked]"

    find("[data-testid=prompt-card][data-state=stacked]", text: "How am I feeling right now").click
    opened = find("[data-testid=prompt-card][data-state=open]", text: "How am I feeling right now")

    # The card opens in its own place: the first card stays first, now stacked.
    cards = all("[data-card-key]").map { |c| [ c.text[0, 25], c["data-state"] ] }
    assert_equal [ "What am I grateful for to", "stacked" ], cards[0]
    assert_equal "open", cards[1][1]
    assert_equal "Response to: How am I feeling right now, and where do I notice it in my body?",
                 page.evaluate_script("document.activeElement.getAttribute('aria-label')")

    # Typing goes straight in; it survives the card going back into the stack.
    page.driver.browser.action.send_keys("Calm").perform
    assert_saved
    find("[data-testid=prompt-card][data-state=stacked]", text: "What am I grateful for today?").click
    find("[data-testid=prompt-card][data-state=stacked]", text: "How am I feeling right now").click
    assert_field "Response to: How am I feeling right now, and where do I notice it in my body?", with: "Calm"
    assert opened
  end

  test "opening a card lower down scrolls to its top" do
    user = create_user
    user.prompt_templates.create!(kind: "fixed", body: "Yet another?")
    user.prompt_templates.create!(kind: "fixed", body: "One more?")
    user.prompt_templates.create!(kind: "fixed", body: "And another?")
    sign_in_as(user)

    find("[data-testid=notes-card][data-state=stacked]").click
    assert_selector "[data-testid=notes-card][data-state=open]"
    top = -> { page.evaluate_script("Math.round(document.querySelector('[data-testid=notes-card]').getBoundingClientRect().top)") }
    # Scrolled so the card's top sits just under the screen edge, or as far as
    # the page goes when the card is near the end.
    at_bottom = page.evaluate_script("Math.ceil(window.scrollY + window.innerHeight) >= document.documentElement.scrollHeight - 1")
    assert at_bottom || (top.() - 16).abs <= 4, "card top at #{top.()}"
    assert_operator top.(), :>=, 0
    assert_equal "General thoughts", page.evaluate_script("document.activeElement.getAttribute('aria-label')")
  end

  test "tapping an open card's question folds it" do
    sign_in_as(create_user)
    find("[data-testid=prompt-card][data-state=open] [data-testid=question]").click
    assert_no_selector "[data-state=open]"
    assert_selector "[data-testid=prompt-card][data-state=stacked]", count: 3

    open_card("[data-testid=notes-card]")
    find("[data-testid=notes-card][data-state=open] [data-testid=question]").click
    assert_selector "[data-testid=notes-card][data-state=stacked]"

    # With every card open, only the tapped one folds, and opens again in place.
    find("[data-testid=toggle-view]").click
    first("[data-testid=prompt-card][data-state=all] [data-testid=question]").click
    assert_selector "[data-testid=prompt-card][data-state=stacked]", count: 1
    assert_selector "[data-testid=prompt-card][data-state=all]", count: 2
    find("[data-testid=prompt-card][data-state=stacked]").click
    assert_no_selector "[data-state=stacked]"
  end

  test "show all questions opens every card, and the choice is remembered" do
    sign_in_as(create_user)
    find("[data-testid=toggle-view]").click

    assert_no_selector "[data-state=stacked]"
    assert_selector "[data-testid=prompt-response]", count: 3
    assert_field "General thoughts"

    visit "/"
    assert_selector "[data-testid=day-page][data-view=all]"
    click_on "Fold every question"
    # Every card folds back into the pile, the first one too.
    assert_no_selector "[data-testid=prompt-card][data-state=open]"
    assert_selector "[data-testid=prompt-card][data-state=stacked]", count: 3
    assert_selector "[data-testid=notes-card][data-state=stacked]"
    # Visiting again starts one at a time, with the first card open.
    visit "/"
    assert_selector "[data-testid=prompt-card][data-state=open]", count: 1
  end

  test "typing in a long answer never moves the page" do
    sign_in_as(create_user)
    answer = find("[data-testid=prompt-card][data-state=open] [data-testid=prompt-response]")
    answer.fill_in(with: ([ "A thought that keeps going so the card has to grow." ] * 30).join("\n"))
    assert_saved
    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    scroll_y = -> { page.evaluate_script("window.scrollY") }
    before = scroll_y.()
    assert_operator before, :>, 0

    answer.send_keys(:end, " and more")
    assert_saved
    assert_equal before, scroll_y.()

    answer.send_keys(:backspace, :backspace)
    assert_saved
    assert_in_delta before, scroll_y.(), 60 # shrinking may settle by a line, never a jump
  end

  test "writing areas fit their text after switching views" do
    sign_in_as(create_user)
    find("[data-testid=add-prompt]").click
    within("[data-testid=prompt-card][data-kind=custom][data-state=open]") do
      fill_in "Prompt", with: "What part of my inner world do I wish someone could see and understand without me having to explain it?"
      fill_in "Response to: your prompt", with: "My grief. I wish I could fully see it, let alone others."
    end
    assert_saved

    heights = lambda do
      page.evaluate_script(<<~JS)
        Array.from(document.querySelectorAll("[data-kind=custom] textarea")).map((t) => t.getBoundingClientRect().height)
      JS
    end
    find("[data-testid=toggle-view]").click
    assert_selector "[data-testid=day-page][data-view=all]"
    switched = heights.()

    visit "/" # the same view, laid out fresh
    assert_selector "[data-testid=day-page][data-view=all]"
    assert_equal heights.(), switched
  end

  test "adding your own question opens it with the cursor in it" do
    sign_in_as(create_user)
    find("[data-testid=add-prompt]").click
    assert_selector "[data-testid=prompt-card][data-kind=custom][data-state=open]"
    assert_equal "Prompt", page.evaluate_script("document.activeElement.getAttribute('aria-label')")
  end

  test "the saved indicator shows briefly, then fades away" do
    sign_in_as(create_user)
    find("[data-testid=prompt-card][data-state=open] [data-testid=prompt-response]").fill_in(with: "Quiet")
    assert_selector "[data-testid=save-status][data-status=saved]", text: "Saved"
    assert_no_selector "[data-testid=save-status]", wait: 3 # faded out (opacity 0)
    assert_selector "[data-testid=save-status][data-status=saved]", visible: :all
  end

  test "the corner menu reaches past days and settings, and steps aside while typing" do
    user = create_user
    sign_in_as(user)

    assert_no_selector "nav[aria-label=Main] [aria-current]"
    find("[data-testid=nav-pebble]").click
    within("[data-testid=nav-menu]") do
      assert_button "Past days"
      assert_button "Settings"
      assert_no_button "Today"
    end
    find("[data-testid=nav-pebble]").click
    assert_no_selector "[data-testid=nav-menu]"

    go_to "Settings"
    assert_current_path "/settings"
    go_to "Today"
    assert_current_path "/"

    open_card "[data-testid=prompt-card]"
    find("[data-state=open] textarea", match: :first).click
    assert_selector "nav[aria-label=Main].opacity-0"
  end

  test "a question's message: written in Settings, read from its open card" do
    user = create_user
    first = user.prompt_templates.fixed.order(:position).first
    sign_in_as(user)
    go_to "Settings"

    open_setting first.body
    fill_in "Message", with: "# Where to look\n- Your shoulders\n- Your jaw\n\n> Just notice."
    assert_saved
    assert_includes first.reload.message, "Your shoulders"
    back_to_settings
    within(first("[data-testid=fixed-templates] [data-testid=template-row]")) { assert_selector "[data-testid=setting-state]", text: "With a message" }
    # Fresh questions' messages come from ChatGPT, not Settings.
    open_setting user.prompt_templates.random.first.body
    assert_selector "[data-testid=setting-kind]", text: "Fresh question"
    assert_no_field "Message"

    visit "/"
    open_card "[data-testid=prompt-card]"
    within("[data-testid=prompt-card][data-state=open]") { find("[data-testid=prompt-read]").click }
    within "[data-testid=prompt-sheet]" do
      assert_selector "h2", text: first.body
      assert_selector ".rn-message h2", text: "Where to look"
      assert_selector ".rn-message li", count: 2
      assert_selector ".rn-message blockquote", text: "Just notice."
      click_on "Close"
    end
    assert_no_selector "[data-testid=prompt-sheet]"
    assert_selector "[data-testid=prompt-card][data-state=open]", count: 1

    # A question without one has nothing to open.
    find("[data-testid=prompt-card][data-state=stacked]", match: :first).click
    within("[data-testid=prompt-card][data-state=open]") { assert_no_selector "[data-testid=prompt-read]" }

    # One ChatGPT wrote can bring its own.
    fresh = user.entries.find_by!(date: user.today).entry_prompts.random.first
    fresh.update!(status: "ready", source: "chatgpt", body: "What did rest look like today?", message: "**Rest** can be small.")
    visit "/"
    find("[data-testid=prompt-card][data-kind=random]").click
    within("[data-testid=prompt-card][data-state=open]") { find("[data-testid=prompt-read]").click }
    within("[data-testid=prompt-sheet]") { assert_selector ".rn-message strong", text: "Rest" }
  end

  test "a question ChatGPT added to today reads like its others, with its message" do
    user = create_user
    Entries::Open.call(user: user, date: user.today)
    added = Prompts::Add.call(user: user, questions: [ { question: "Who could you call tonight?", message: "- Your sister\n- An old friend" } ]).added.sole
    sign_in_as(user)

    open_card "[data-testid=prompt-card][data-kind=custom]"
    within "[data-testid=prompt-card][data-kind=custom][data-state=open]" do
      assert_text "Written for you by ChatGPT"
      assert_no_text "Your question"
      assert_selector "[data-testid=prompt-body]", text: "Who could you call tonight?"
      assert_no_field "Prompt" # its words aren't the user's to edit
      find("[data-testid=prompt-read]").click
    end
    within("[data-testid=prompt-sheet]") { assert_selector ".rn-message li", count: 2 }
    within("[data-testid=prompt-sheet]") { click_on "Close" }

    within("[data-testid=prompt-card][data-kind=custom][data-state=open]") { find("[data-testid=prompt-response]").fill_in(with: "My sister") }
    assert_saved
    assert_equal [ "My sister", "Who could you call tonight?" ], added.reload.values_at(:response, :body)
  end
end
