require "application_system_test_case"

# Settings: a quiet list (each row its words and one line of state), each
# question or renewal with its own page holding every control.
class SettingsTest < ApplicationSystemTestCase
  def create_user(**attrs) = super(time_zone: "UTC", **attrs)

  test "each row says its state in one short line" do
    user = create_user
    fixed = user.prompt_templates.fixed.order(:position).to_a
    fixed.first.update!(message: "Notice the small things.")
    user.renewals.create!(name: "Walk outside", inspirations: [ "Around the block", "To the park" ], message: "Notice the air.")
    user.renewals.create!(name: "Drink water")
    user.renewals.create!(name: "Stretch", every_n_days: 3)
    user.renewals.create!(name: "Call someone I love", paused_until: user.today + 8)
    sign_in_as(user)
    go_to "Settings"

    rows = all("[data-testid=fixed-templates] [data-testid=template-row]")
    within(rows[0]) { assert_selector "[data-testid=setting-state]", text: "With a message" }
    within(rows[1]) { assert_no_selector "[data-testid=setting-state]" }

    within("[data-testid=renewal-setting]", text: "Walk outside") { assert_selector "[data-testid=setting-state]", exact_text: "Every day, with 2 ideas and a message" }
    within("[data-testid=renewal-setting]", text: "Drink water") { assert_no_selector "[data-testid=setting-state]" }
    within("[data-testid=renewal-setting]", text: "Stretch") { assert_selector "[data-testid=setting-state]", text: /\AEvery 3 days, (due today|next on \w+)/ }
    within("[data-testid=renewal-setting][data-paused]", text: "Call someone I love") do
      assert_selector "[data-testid=setting-state]", exact_text: "Paused until #{(user.today + 8).strftime('%A, %B %-d')}"
    end
  end

  test "reordering a section, and removing from it" do
    user = create_user
    user.renewals.create!(name: "Walk outside")
    user.renewals.create!(name: "Stretch")
    user.renewals.create!(name: "Drink water")
    sign_in_as(user)
    go_to "Settings"

    find("[data-testid=reorder-renewals]").click
    assert_button "Done"
    # Only this section changes; the rows lose their chevrons for arrows.
    assert_button "Move Walk outside up", disabled: true
    click_on "Move Walk outside down"
    assert_equal [ "Stretch", "Walk outside", "Drink water" ], all("[data-testid=renewal-setting]").map(&:text)
    assert_eventually { user.renewals.reload.order(:position).pluck(:name) == [ "Stretch", "Walk outside", "Drink water" ] }

    accept_confirm { click_on "Remove Drink water" }
    assert_selector "[data-testid=renewal-setting]", count: 2
    assert_eventually { !user.renewals.exists?(name: "Drink water") }

    click_on "Done"
    assert_selector "[data-testid=renewal-setting] a", count: 2
    assert_button "Reorder", count: 2 # questions for every day, and renewals
  end

  test "deleting from a question's own page, and a page that's gone" do
    user = create_user
    template = user.prompt_templates.fixed.order(:position).first
    sign_in_as(user)
    go_to "Settings"
    open_setting template.body
    assert_selector "[data-testid=setting-kind]", text: "Question for every day"
    assert_field "Daily question", with: template.body

    dismiss_confirm { click_on "Delete this question" }
    assert PromptTemplate.exists?(template.id)
    accept_confirm { click_on "Delete this question" }
    assert_selector "[data-testid=fixed-templates]"
    assert_no_selector "[data-testid=template-row]", text: template.body
    assert_eventually { !PromptTemplate.exists?(template.id) }

    visit "/settings/questions/#{template.id}"
    assert_text "This question isn't here any more."
    find("[data-testid=settings-back]").click
    assert_selector "[data-testid=fixed-templates]"
  end

  test "a renewal's page opens straight from its address and keeps edits on the way back" do
    user = create_user
    walk = user.renewals.create!(name: "Walk outside")
    sign_in_as(user)
    visit "/settings/renewals/#{walk.id}"
    assert_field "Renewal", with: "Walk outside"
    fill_in "Renewal", with: "Walk by the river"
    click_on "Now and then"
    assert_selector "[data-testid=every-n-days]", text: "3"
    find("[data-testid=settings-back]").click

    within("[data-testid=renewal-setting]") do
      assert_selector "[data-testid=setting-text]", text: "Walk by the river"
      assert_selector "[data-testid=setting-state]", text: "Every 3 days"
    end
    assert_saved
    assert_equal [ "Walk by the river", 3 ], [ walk.reload.name, walk.every_n_days ]
  end

  test "another user's question isn't anyone else's to open" do
    other = create_user
    theirs = other.prompt_templates.fixed.first
    sign_in_as(create_user)
    visit "/settings/questions/#{theirs.id}"
    assert_text "This question isn't here any more."
  end

  private

  def assert_eventually(seconds = 8)
    deadline = Time.current + seconds
    sleep 0.1 until yield || Time.current > deadline
    assert yield
  end
end
