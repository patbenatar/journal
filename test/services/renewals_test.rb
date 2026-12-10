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
end
