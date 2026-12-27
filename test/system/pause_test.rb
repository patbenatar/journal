require "application_system_test_case"

# Pausing a question or renewal for a few days from Settings: it leaves
# today's page until the pause ends, and resuming brings it back at once.
class PauseTest < ApplicationSystemTestCase
  def create_user(**attrs) = super(time_zone: "UTC", **attrs)

  def open_template_card(template)
    card = find("[data-testid=prompt-card]", text: template.body)
    card.click if card[:"data-state"] == "stacked"
    assert_selector "[data-testid=prompt-card][data-state=open]", text: template.body
  end

  test "pausing a question, changing how long, and resuming it" do
    user = create_user
    sign_in_as(user)
    assert_selector "[data-testid=prompt-card]", count: 3
    template = user.prompt_templates.fixed.order(:position).first
    assert_selector "[data-testid=prompt-card]", text: template.body

    go_to "Settings"
    open_setting template.body
    within "[data-testid=setting-pause]" do
      click_on "Pause for a few days"
      assert_selector "[data-testid=pause-days]", text: "3"
      assert_selector "[data-testid=paused-until]", text: "Back on #{(user.today + 3).strftime('%A')}"
    end
    # One tap pauses it, with nothing more to confirm.
    assert_eventually { template.reload.paused_until == user.today + 3 }
    within "[data-testid=setting-pause]" do
      click_on "More days"
      assert_selector "[data-testid=pause-days]", text: "4"
      assert_selector "[data-testid=paused-until]", text: "Back on #{(user.today + 4).strftime('%A')}"
    end
    assert_eventually { template.reload.paused_until == user.today + 4 }

    # The list says so on the way back, and the row rests.
    back_to_settings
    paused_line = "Paused until #{(user.today + 4).strftime('%A, %B %-d')}"
    within first("[data-testid=fixed-templates] [data-testid=template-row]") do
      assert_selector "[data-testid=setting-state]", text: paused_line
    end
    assert_selector "[data-testid=template-row][data-paused]", count: 1

    # It's kept: Settings opened again from scratch still show it paused.
    visit "/settings"
    within(first("[data-testid=fixed-templates] [data-testid=template-row]")) { assert_selector "[data-testid=setting-state]", text: paused_line }

    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 2
    assert_no_selector "[data-testid=prompt-card]", text: template.body
    assert_selector "[data-testid=horizon][data-total='2']"

    go_to "Settings"
    open_setting template.body
    within "[data-testid=setting-pause]" do
      assert_selector "[data-testid=pause-days]", text: "4"
      click_on "Fewer days"
      assert_selector "[data-testid=pause-days]", text: "3"
    end
    assert_eventually { template.reload.paused_until == user.today + 3 }

    within "[data-testid=setting-pause]" do
      click_on "Resume now"
      assert_button "Pause for a few days"
    end
    assert_eventually { template.reload.paused_until.nil? }
    back_to_settings
    assert_no_selector "[data-testid=template-row][data-paused]"

    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 3
    assert_selector "[data-testid=prompt-card]", text: template.body
  end

  test "pausing a question from its card on today's page" do
    user = create_user
    sign_in_as(user)
    template = user.prompt_templates.fixed.order(:position).first
    open_template_card(template)
    within(find("[data-testid=prompt-card][data-state=open]", text: template.body)) { click_on "Prompt options" }
    find("[data-testid=pause-prompt]").click
    assert_selector "[data-testid=pause-prompt-title]", text: "You can resume it any time in Settings"
    find("[data-testid=pause-prompt-7]").click

    assert_selector "[data-testid=prompt-card]", count: 2
    assert_no_selector "[data-testid=prompt-card]", text: template.body
    assert_eventually { template.reload.paused_until == user.today + 7 }

    # Still off the page when it loads again, and paused in Settings.
    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 2
    assert_no_selector "[data-testid=prompt-card]", text: template.body
    go_to "Settings"
    within(first("[data-testid=fixed-templates] [data-testid=template-row]")) { assert_selector "[data-testid=setting-state]", text: "Paused until" }
    open_setting template.body
    within "[data-testid=setting-pause]" do
      assert_selector "[data-testid=pause-days]", text: "7"
      click_on "Resume now"
    end
    assert_eventually { template.reload.paused_until.nil? }
    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 3
  end

  test "pausing an answered question from its card keeps it on today's page" do
    user = create_user
    template = user.prompt_templates.fixed.order(:position).first
    Entries::Open.call(user: user, date: user.today).entry_prompts.find_by!(prompt_template: template).update!(response: "Already said something")
    sign_in_as(user)
    open_template_card(template)
    within(find("[data-testid=prompt-card][data-state=open]", text: template.body)) { click_on "Prompt options" }
    find("[data-testid=pause-prompt]").click
    assert_selector "[data-testid=pause-prompt-title]", text: "What you wrote today stays"
    click_on "Cancel"
    assert_no_selector "[data-testid=pause-prompt-title]"
    assert_nil template.reload.paused_until

    within(find("[data-testid=prompt-card][data-state=open]", text: template.body)) { click_on "Prompt options" }
    find("[data-testid=pause-prompt]").click
    find("[data-testid=pause-prompt-3]").click
    assert_eventually { template.reload.paused_until == user.today + 3 }
    assert_selector "[data-testid=prompt-card]", count: 3
    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 3
  end

  test "past pages have nothing to pause" do
    user = create_user
    Entries::Open.call(user: user, date: user.today - 1)
    sign_in_as(user)
    visit "/day/#{(user.today - 1).iso8601}"
    open_card "[data-testid=prompt-card][data-kind=fixed]"
    within(find("[data-testid=prompt-card][data-state=open]", match: :first)) { click_on "Prompt options" }
    assert_selector "[data-testid=remove-prompt]"
    assert_no_selector "[data-testid=pause-prompt]"
  end

  test "a question of your own can't be paused" do
    user = create_user
    sign_in_as(user)
    find("[data-testid=add-prompt]").click
    within(find("[data-testid=prompt-card][data-kind=custom][data-state=open]")) { click_on "Prompt options" }
    assert_selector "[data-testid=remove-prompt]"
    assert_no_selector "[data-testid=pause-prompt]"
  end

  test "an answered question stays on today's page while paused" do
    user = create_user
    template = user.prompt_templates.fixed.order(:position).first
    Entries::Open.call(user: user, date: user.today).entry_prompts.find_by!(prompt_template: template).update!(response: "Already said something")
    template.update!(paused_until: user.today + 2)

    sign_in_as(user)
    assert_selector "[data-testid=prompt-card]", count: 3
  end

  test "pausing a renewal, and resuming it" do
    user = create_user
    user.renewals.create!(name: "Walk outside")
    sign_in_as(user)
    assert_button "Mark done: Walk outside"

    go_to "Settings"
    open_setting "Walk outside"
    within "[data-testid=setting-pause]" do
      click_on "Pause for a few days"
      assert_selector "[data-testid=paused-until]"
    end
    assert_eventually { user.renewals.first.paused_until == user.today + 3 }

    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 3
    assert_no_button "Mark done: Walk outside"

    go_to "Settings"
    within("[data-testid=renewal-setting]") { assert_selector "[data-testid=setting-state]", text: "Paused until" }
    open_setting "Walk outside"
    within("[data-testid=setting-pause]") { click_on "Resume now" }
    assert_eventually { user.renewals.first.paused_until.nil? }
    visit "/"
    assert_button "Mark done: Walk outside"
  end

  private

  # Saves go out a moment after the last change.
  def assert_eventually(seconds = 8)
    deadline = Time.current + seconds
    sleep 0.1 until yield || Time.current > deadline
    assert yield
  end
end
