require "application_system_test_case"

class RenewalsTest < ApplicationSystemTestCase
  test "setting up renewals in Settings" do
    user = create_user
    sign_in_as(user)
    go_to "Settings"

    find("[data-testid=add-renewal]").click
    fill_in "Renewal", with: "Walk outside"
    find("[data-testid=add-renewal]").click
    assert_selector "[data-testid=renewal-setting]", count: 2
    within all("[data-testid=renewal-setting]").last do
      fill_in "Renewal", with: "Call someone I love"
      click_on "Now and then"
      assert_selector "[data-testid=every-n-days]", text: "3"
      click_on "More days"
      assert_selector "[data-testid=every-n-days]", text: "4"
      assert_selector "[data-testid=renewal-next]", text: /Next on|Due today/
    end
    assert_saved

    assert_equal [ [ "Walk outside", 1 ], [ "Call someone I love", 4 ] ], user.renewals.reload.map { |r| [ r.name, r.every_n_days ] }

    # Today's page follows Settings straight away.
    visit "/"
    within("[data-testid=renewals]") { assert_button "Mark done: Walk outside" }
  end

  test "ticking renewals off, seeing finished ones, and undoing" do
    user = create_user
    %w[Stretch Walk Read].each { |name| user.renewals.create!(name: name) }
    sign_in_as(user)

    within "[data-testid=renewals]" do
      assert_selector "[data-testid=renewals-progress][aria-label='0 of 3 renewals done']"
      click_on "Mark done: Stretch"
      # Finished ones leave the list and land on the line.
      assert_no_button "Mark done: Stretch"
      assert_no_selector "[data-testid=renewal]", text: "Stretch"
      assert_selector "[data-testid=renewals-progress][aria-label='1 of 3 renewals done']"

      # The full list shows them, and stays open while you tick and untick.
      find("[data-testid=renewals-toggle]").click
      click_on "Stretch, done. Undo"
      assert_button "Mark done: Stretch"
      click_on "Mark done: Walk"
      assert_button "Walk, done. Undo"
      click_on "Mark done: Stretch"
      click_on "Mark done: Read"
      assert_selector "[data-testid=renewals-progress][aria-label='3 of 3 renewals done']"
      assert_selector "[data-testid=renewals-finale]"
      assert_selector "[data-testid=renewal][data-done]", count: 3
      assert_equal "true", find("[data-testid=renewals-toggle]")["aria-expanded"]
    end

    # The browser's clock picks the day, so take the page it opened.
    entry = user.entries.order(:date).last
    assert entry.entry_renewals.reload.all?(&:done?)

    # The open list is remembered on this device.
    visit "/"
    within "[data-testid=renewals]" do
      assert_selector "[data-testid=renewal][data-done]", count: 3
      find("[data-testid=renewals-toggle]").click
      assert_no_selector "[data-testid=renewal]"
      assert_selector "[data-testid=renewals-finale]"
    end
  end

  test "a past day keeps its renewals as they were" do
    user = create_user
    user.renewals.create!(name: "Stretch")
    past = Entries::Open.call(user: user, date: user.today - 2)
    past.entry_renewals.first.update!(completed_at: 2.days.ago)
    user.renewals.first.update!(name: "Stretch slowly")
    sign_in_as(user)

    visit "/day/#{(user.today - 2).iso8601}"
    within "[data-testid=renewals]" do
      assert_selector "[data-testid=renewals-progress][aria-label='1 of 1 renewals done']"
      find("[data-testid=renewals-toggle]").click
      assert_button "Stretch, done. Undo"
      assert_no_text "Stretch slowly"
    end
  end

  test "no renewals, no section" do
    sign_in_as(create_user)
    assert_selector "[data-testid=day-page]"
    assert_no_selector "[data-testid=renewals]"
  end
end
