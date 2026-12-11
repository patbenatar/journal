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
    assert_button "Mark done: Walk outside"
  end

  test "ticking renewals off, seeing finished ones, and undoing" do
    user = create_user
    %w[Stretch Walk Read].each { |name| user.renewals.create!(name: name) }
    sign_in_as(user)

    # One line for the whole page: three renewals and three questions.
    assert_selector "[data-testid=horizon][data-landed='0'][data-total='6']"
    within "[data-testid=renewals]" do
      click_on "Mark done: Stretch"
      # Finished ones leave the list and land on the line.
      assert_no_button "Mark done: Stretch"
      assert_no_selector "[data-testid=renewal]", text: "Stretch"
    end
    assert_selector "[data-testid=horizon][data-landed='1']"

    # Tapping the line shows them, and the list stays open while you tick and untick.
    find("[data-testid=horizon]").click
    within "[data-testid=renewals]" do
      click_on "Stretch, done. Undo"
      assert_button "Mark done: Stretch"
      click_on "Mark done: Walk"
      assert_button "Walk, done. Undo"
      click_on "Mark done: Stretch"
      click_on "Mark done: Read"
      assert_selector "[data-testid=renewal][data-done]", count: 3
    end
    assert_selector "[data-testid=horizon][data-landed='3']"
    assert_equal "true", find("[data-testid=horizon]")["aria-expanded"]
    # The questions are still to come.
    assert_no_selector "[data-testid=horizon-finale]"

    # The browser's clock picks the day, so take the page it opened.
    entry = user.entries.order(:date).last
    assert entry.entry_renewals.reload.all?(&:done?)

    # The open list is remembered on this device.
    visit "/"
    assert_selector "[data-testid=renewal][data-done]", count: 3
    find("[data-testid=horizon]").click
    assert_no_selector "[data-testid=renewal]"
  end

  test "a question counts once it has a few words and is folded, and erasing it takes it back" do
    user = create_user
    sign_in_as(user)
    assert_selector "[data-testid=horizon][data-landed='0'][data-total='3']"
    # No renewals, so nothing for the line to show.
    assert_no_selector "[data-testid=horizon][aria-expanded]"

    card = "[data-testid=prompt-card][data-state=open]"
    # Folded questions carry a small circle; the open one has none, so its
    # question and answer share one edge.
    assert_selector "[data-testid=prompt-card][data-state=stacked] [data-box]"
    assert_no_selector "#{card} [data-box]"
    find(card).fill_in("Response to: What am I grateful for today?", with: "Rain")
    assert_saved
    find("#{card} [data-testid=question]").click
    # One word isn't an answer yet.
    assert_selector "[data-testid=horizon][data-landed='0']"

    find("[data-testid=prompt-card][data-state=stacked]", text: "What am I grateful for today?").click
    find(card).fill_in("Response to: What am I grateful for today?", with: "Rain on the window this morning")
    # Opening another question folds this one, and it counts.
    find("[data-testid=prompt-card][data-state=stacked]", text: "How am I feeling right now").click
    assert_selector "[data-testid=horizon][data-landed='1']"
    assert_selector "[data-testid=prompt-card][data-done]", text: "What am I grateful for today?"
    prompt = user.entries.order(:date).last.entry_prompts.find_by(body: "What am I grateful for today?")
    assert_predicate prompt.reload, :done?

    # Erasing the answer takes its mark back off the line.
    find("[data-testid=prompt-card][data-state=stacked]", text: "What am I grateful for today?").click
    find(card).fill_in("Response to: What am I grateful for today?", with: "")
    assert_selector "[data-testid=horizon][data-landed='0']"
    assert_saved
    assert_not prompt.reload.done?
  end

  test "the finale plays when everything on the page is done" do
    user = create_user
    user.renewals.create!(name: "Stretch")
    sign_in_as(user)
    assert_selector "[data-testid=horizon]"
    entry = user.entries.order(:date).last
    entry.entry_prompts.each { |p| p.update!(response: "Something worth writing down", completed_at: Time.current) }

    visit "/"
    assert_selector "[data-testid=horizon][data-landed='3'][data-total='4']"
    assert_no_selector "[data-testid=horizon-finale]"
    click_on "Mark done: Stretch"
    assert_selector "[data-testid=horizon][data-landed='4']"
    assert_selector "[data-testid=horizon-finale]"
  end

  test "a past day keeps its renewals as they were" do
    user = create_user
    user.renewals.create!(name: "Stretch")
    past = Entries::Open.call(user: user, date: user.today - 2)
    past.entry_renewals.first.update!(completed_at: 2.days.ago)
    user.renewals.first.update!(name: "Stretch slowly")
    sign_in_as(user)

    visit "/day/#{(user.today - 2).iso8601}"
    assert_selector "[data-testid=horizon][data-landed='1']"
    find("[data-testid=horizon]").click
    assert_button "Stretch, done. Undo"
    assert_no_text "Stretch slowly"
  end

  test "no renewals, no list" do
    sign_in_as(create_user)
    assert_selector "[data-testid=day-page]"
    assert_no_selector "[data-testid=renewals]"
  end
end
