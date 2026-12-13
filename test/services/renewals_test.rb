require "test_helper"

class RenewalsTest < ActiveSupport::TestCase
  setup do
    @user = create_user
    @today = @user.today
  end

  test "an every-day renewal is due every day" do
    walk = @user.renewals.create!(name: "Walk outside")
    assert (@today..(@today + 20)).all? { |d| walk.due_on?(d) }
  end

  test "a now-and-then renewal is due exactly once in every window, never back to back" do
    [ 2, 3, 5, 7, 14 ].each do |n|
      call = @user.renewals.create!(name: "Call someone", every_n_days: n)
      days = (@today...(@today + n * 12)).select { |d| call.due_on?(d) }
      assert_equal 12, days.size, "every #{n}"
      days.each_slice(1).with_index { |(d), w| assert_includes (@today + w * n)...(@today + (w + 1) * n), d }
      days.each_cons(2) { |a, b| assert (b - a) >= (n / 2.0).ceil, "every #{n}: #{a} then #{b}" }
      assert_not call.due_on?(@today - 1)
    end
  end

  test "the schedule is stable and changing the rhythm starts it again from today" do
    call = @user.renewals.create!(name: "Call someone", every_n_days: 4, starts_on: @today - 10)
    picks = (@today..(@today + 20)).select { |d| call.due_on?(d) }
    assert_equal picks, (@today..(@today + 20)).select { |d| call.reload.due_on?(d) }

    call.update!(every_n_days: 3)
    assert_equal @today, call.starts_on
    assert_equal 3, call.upcoming(from: @today).size
  end

  test "a new page gets the renewals due that day, in order" do
    @user.renewals.create!(name: "Stretch")
    @user.renewals.create!(name: "Walk")
    @user.renewals.create!(name: "")
    entry = Entries::Open.call(user: @user, date: @today)
    assert_equal %w[Stretch Walk], entry.entry_renewals.map(&:name)
  end

  test "today follows Settings, but finished renewals stay and past pages never change" do
    stretch = @user.renewals.create!(name: "Stretch")
    walk = @user.renewals.create!(name: "Walk")
    past = Entries::Open.call(user: @user, date: @today - 1)
    today = Entries::Open.call(user: @user, date: @today)
    today.entry_renewals.find_by(renewal: walk).update!(completed_at: Time.current)

    stretch.update!(name: "Stretch slowly")
    walk.update!(name: "Walk far")
    @user.renewals.create!(name: "Read")
    Renewals::Sync.call(entry: today)
    assert_equal [ "Stretch slowly", "Walk", "Read" ], today.entry_renewals.map(&:name)

    stretch.destroy!
    walk.destroy!
    Renewals::Sync.call(entry: today.reload)
    assert_equal %w[Read Walk], today.entry_renewals.map(&:name)
    assert_equal %w[Stretch Walk], past.reload.entry_renewals.map(&:name)
  end

  test "each time a renewal comes up, one of its ideas comes with it, none repeating until all have" do
    ideas = [ "Look through old photos", "Write a letter", "Sit somewhere quiet", "Play the song" ]
    grieve = @user.renewals.create!(name: "Active grieving", inspirations: ideas + [ "  ", "" ], starts_on: @today - 20)
    given = (0..11).map { |d| Entries::Open.call(user: @user, date: @today - 20 + d).entry_renewals.first.inspiration }

    given.each_slice(4) { |bag| assert_equal ideas.sort, bag.sort }
    given.each_cons(2) { |a, b| assert_not_equal a, b }
    assert_equal "", Entries::Open.call(user: create_user.tap { |u| u.renewals.create!(name: "Walk") }, date: @today).entry_renewals.first.inspiration
  end

  test "today keeps its idea while it's listed and picks again when it's edited away" do
    walk = @user.renewals.create!(name: "Walk", inspirations: [ "By the river" ])
    today = Entries::Open.call(user: @user, date: @today)
    row = today.entry_renewals.first
    assert_equal "By the river", row.inspiration

    walk.update!(inspirations: [ "By the river", "Up the hill" ])
    Renewals::Sync.call(entry: today)
    assert_equal "By the river", row.reload.inspiration

    walk.update!(inspirations: [ "Up the hill" ])
    Renewals::Sync.call(entry: today)
    assert_equal "Up the hill", row.reload.inspiration

    row.update!(completed_at: Time.current)
    walk.update!(inspirations: [ "Around the park" ])
    Renewals::Sync.call(entry: today)
    assert_equal "Up the hill", row.reload.inspiration, "a finished one keeps what it had"
  end

  test "today's row follows the renewal's message; finished and past rows keep theirs" do
    mantras = @user.renewals.create!(name: "Read my mantras", message: "I am allowed to rest.")
    past = Entries::Open.call(user: @user, date: @today - 1)
    today = Entries::Open.call(user: @user, date: @today)
    assert_equal "I am allowed to rest.", today.entry_renewals.first.message

    mantras.update!(message: "This will pass.")
    Renewals::Sync.call(entry: today)
    assert_equal "This will pass.", today.entry_renewals.first.reload.message
    assert_equal "I am allowed to rest.", past.reload.entry_renewals.first.message

    today.entry_renewals.first.update!(completed_at: Time.current)
    mantras.update!(message: "")
    Renewals::Sync.call(entry: today)
    assert_equal "This will pass.", today.entry_renewals.first.reload.message
  end

  test "ideas must be a short list of text" do
    walk = @user.renewals.create!(name: "Walk")
    assert_not walk.update(inspirations: [ 1, 2 ])
    assert_not walk.update(inspirations: [ "x" * 1001 ])
    assert_not walk.update(inspirations: [ "idea" ] * 201)
    assert walk.update(inspirations: [ "By the river" ])
  end
end
