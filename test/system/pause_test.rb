require "application_system_test_case"

# Pausing a question or renewal for a few days from Settings: it leaves
# today's page until the pause ends, and resuming brings it back at once.
class PauseTest < ApplicationSystemTestCase
  def create_user(**attrs) = super(time_zone: "UTC", **attrs)

  test "pausing a question, changing how long, and resuming it" do
    user = create_user
    sign_in_as(user)
    assert_selector "[data-testid=prompt-card]", count: 3
    template = user.prompt_templates.fixed.order(:position).first
    assert_selector "[data-testid=prompt-card]", text: template.body

    go_to "Settings"
    within first("[data-testid=fixed-templates] [data-testid=template-row]") do
      click_on "Pause for a few days"
      assert_selector "[data-testid=pause-days]", text: "3"
      click_on "More days"
      assert_selector "[data-testid=pause-days]", text: "4"
      find("[data-testid=pause-confirm]").click
      assert_selector "[data-testid=paused-until]", text: "Back on"
    end
    assert_eventually { template.reload.paused_until == user.today + 4 }

    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 2
    assert_no_selector "[data-testid=prompt-card]", text: template.body
    assert_selector "[data-testid=horizon][data-total='2']"

    go_to "Settings"
    within first("[data-testid=fixed-templates] [data-testid=template-row]") do
      assert_selector "[data-testid=pause-days]", text: "4"
      click_on "Fewer days"
      assert_selector "[data-testid=pause-days]", text: "3"
    end
    assert_eventually { template.reload.paused_until == user.today + 3 }

    within first("[data-testid=fixed-templates] [data-testid=template-row]") do
      click_on "Resume now"
      assert_button "Pause for a few days"
    end
    assert_eventually { template.reload.paused_until.nil? }

    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 3
    assert_selector "[data-testid=prompt-card]", text: template.body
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
    within find("[data-testid=renewal-setting]") do
      click_on "Pause for a few days"
      click_on "Cancel"
      assert_button "Pause for a few days"
      click_on "Pause for a few days"
      find("[data-testid=pause-confirm]").click
      assert_selector "[data-testid=paused-until]"
    end
    assert_eventually { user.renewals.first.paused_until == user.today + 3 }

    visit "/"
    assert_selector "[data-testid=prompt-card]", count: 3
    assert_no_button "Mark done: Walk outside"

    go_to "Settings"
    within find("[data-testid=renewal-setting]") { click_on "Resume now" }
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
