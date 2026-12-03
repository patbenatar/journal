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
    within "[data-testid=prompt-card][data-kind=random]" do
      assert_selector "[data-testid=prompt-body]"
      assert_selector "[data-testid=prompt-response]"
    end
  end

  test "responses and general thoughts autosave without a save button" do
    user = create_user
    sign_in_as(user)

    first("[data-testid=prompt-response]").fill_in(with: "Morning light")
    find("[data-testid=notes]").fill_in(with: "A slow, good day")
    assert_saved
    assert_no_button "Save"

    visit "/"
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
    assert_field "Prompt", with: "What surprised me?"
  end

  test "removing a prompt from today's page" do
    sign_in_as(create_user)
    within(first("[data-testid=prompt-card]")) { click_on "Prompt options" }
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

    click_on "Past"
    find("[data-testid=history-row]", text: "Back then").click
    assert_current_path "/day/#{entry.date.iso8601}"
    find("[data-testid=notes]").fill_in(with: "Back then, revisited")
    assert_saved

    assert_equal "Back then, revisited", entry.reload.notes
  end

  test "a missing past day can be started" do
    user = create_user
    sign_in_as(user)
    click_on "Previous day"

    assert_text "You didn't write on this day."
    click_on "Start a page"
    assert_selector "[data-testid=day-page]"
    assert user.entries.exists?(date: user.today - 1)
  end

  test "daily prompts set up in settings appear on new pages" do
    user = create_user
    sign_in_as(user)
    click_on "Settings"

    find("[data-testid=add-fixed]").click
    within all("[data-testid=fixed-templates] [data-testid=template-row]").last do
      find("textarea").fill_in(with: "What did I learn today?")
    end
    find("[data-testid=personal-context]").fill_in(with: "Starting a new job")
    assert_saved

    assert_equal "Starting a new job", user.reload.personal_context
    page_for_yesterday = Entries::Open.call(user: user, date: user.today - 1)
    assert_includes page_for_yesterday.entry_prompts.map(&:body), "What did I learn today?"
  end
end
