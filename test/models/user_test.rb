require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "a new account starts with example fixed and fresh prompts" do
    user = create_user
    assert_equal User::DEFAULT_FIXED_PROMPTS, user.prompt_templates.fixed.pluck(:body)
    assert_equal User::DEFAULT_RANDOM_INSTRUCTIONS, user.prompt_templates.random.pluck(:body)
  end

  test "today follows the user's time zone" do
    travel_to Time.utc(2026, 12, 2, 6, 0) do # 10pm Dec 1 in Los Angeles
      assert_equal Date.new(2026, 12, 1), create_user(time_zone: "America/Los_Angeles").today
      assert_equal Date.new(2026, 12, 2), create_user(time_zone: "Europe/London").today
    end
  end

  test "rejects unknown time zones" do
    user = User.new(email: "x@example.com", password: PASSWORD, time_zone: "Mars/Olympus")
    assert_not user.valid?
    assert_includes user.errors[:time_zone], "is not a recognized time zone"
  end
end
