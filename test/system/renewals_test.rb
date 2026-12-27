require "application_system_test_case"

class RenewalsTest < ApplicationSystemTestCase
  test "setting up renewals in Settings" do
    user = create_user
    sign_in_as(user)
    go_to "Settings"

    find("[data-testid=add-renewal]").click
    assert_selector "[data-testid=setting-kind]", text: "Renewal"
    fill_in "Renewal", with: "Walk outside"
    back_to_settings
    find("[data-testid=add-renewal]").click
    fill_in "Renewal", with: "Call someone I love"
    click_on "Now and then"
    assert_selector "[data-testid=every-n-days]", text: "3"
    click_on "More days"
    assert_selector "[data-testid=every-n-days]", text: "4"
    assert_selector "[data-testid=renewal-next]", text: /Next on|Due today/
    back_to_settings
    assert_selector "[data-testid=renewal-setting]", count: 2
    within all("[data-testid=renewal-setting]").last do
      assert_text "Call someone I love"
      assert_selector "[data-testid=setting-state]", text: /\AEvery 4 days, (next on|due today)/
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

  test "giving a renewal ideas, pasting a list, and getting one on the page" do
    user = create_user
    grieve = user.renewals.create!(name: "Active grieving")
    sign_in_as(user)
    go_to "Settings"

    open_setting "Active grieving"
    within "[data-testid=setting-ideas]" do
      find("[data-testid=add-idea]").click
      fill_in "Idea", with: "Look through old photos"
      # Enter starts the next idea.
      find_field("Idea").send_keys(:enter)
      assert_selector "[data-testid=idea]", count: 2
      # Pasting a list from Notes splits it, one idea a line, markers dropped.
      paste_into all("textarea[aria-label=Idea]").last, "- Write them a letter\n* Play our song\n\n•Sit by the water\n"
      assert_selector "[data-testid=idea]", count: 4
      assert_equal [ "Look through old photos", "Write them a letter", "Play our song", "Sit by the water" ], all("textarea[aria-label=Idea]").map(&:value)
      all("[aria-label='Remove idea']")[1].click
      assert_selector "[data-testid=idea]", count: 3
    end
    assert_saved
    assert_equal [ "Look through old photos", "Play our song", "Sit by the water" ], grieve.reload.inspirations
    back_to_settings
    within("[data-testid=renewal-setting]") { assert_selector "[data-testid=setting-state]", text: "Every day, with 3 ideas" }

    visit "/"
    idea = find("[data-testid=renewal-idea]").text
    assert_includes grieve.inspirations, idea
  end

  test "a renewal's message: written in Settings, read from the day page, finished from its sheet" do
    user = create_user
    mantras = user.renewals.create!(name: "Read my mantras")
    sign_in_as(user)
    go_to "Settings"

    open_setting "Read my mantras"
    fill_in "Message", with: "# For heavy mornings\n- I am allowed to rest.\n- This will pass.\n\n**Breathe** in for four."
    assert_saved
    assert_includes mantras.reload.message, "I am allowed to rest."

    visit "/"
    assert_selector "[data-testid=renewal-has-message]"
    # The circle still finishes it in one tap, without opening anything.
    within("[data-testid=renewals]") { click_on "Mark done: Read my mantras" }
    assert_no_selector "[data-testid=renewal]", text: "Read my mantras"
    assert_no_selector "[data-testid=renewal-sheet]"
    assert_selector "[data-testid=horizon][data-landed='1']"
    find("[data-testid=horizon]").click
    click_on "Read my mantras, done. Undo"
    find("[data-testid=horizon]").click
    assert_selector "[data-testid=horizon][data-landed='0']"

    # Anywhere else on the row opens the message, set out as written.
    find("[data-testid=renewal]", text: "Read my mantras").click
    within "[data-testid=renewal-sheet]" do
      assert_selector "h2", text: "Read my mantras"
      assert_selector ".rn-message h2", text: "For heavy mornings"
      assert_selector ".rn-message li", count: 2
      assert_selector ".rn-message strong", text: "Breathe"
      click_on "Close"
    end
    assert_no_selector "[data-testid=renewal-sheet]"

    # Its circle in the sheet finishes it like the row's: the sheet goes and the mark lands.
    find("[data-testid=renewal-open]").click
    within("[data-testid=renewal-sheet]") { click_on "Mark done: Read my mantras" }
    assert_no_selector "[data-testid=renewal-sheet]"
    assert_selector "[data-testid=horizon][data-landed='1']"
    assert_no_selector "[data-testid=renewal]", text: "Read my mantras"
    assert user.entries.order(:date).last.entry_renewals.first.done?
  end

  private

  def paste_into(field, text)
    field.click
    page.execute_script(<<~JS, field.native, text)
      const [el, text] = arguments
      const data = new DataTransfer()
      data.setData("text/plain", text)
      el.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))
    JS
  end
end
