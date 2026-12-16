require "test_helper"

class PromptsSubmitTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  setup do
    @user = create_user(fresh_question_source: "chatgpt")
    @user.prompt_templates.create!(kind: "random", body: "About work")
  end

  def at_local_hour(hour, &)
    travel_to(@user.zone.now.change(hour: hour, min: 30), &)
  end

  test "before the deadline, ChatGPT's slots wait instead of being generated" do
    at_local_hour(7) do
      entry = Entries::Open.call(user: @user, date: @user.today)
      assert_enqueued_jobs 0
      assert_equal %w[chatgpt chatgpt], entry.entry_prompts.random.map(&:source)
      assert entry.entry_prompts.random.all?(&:pending?)
      assert_not Prompts::Fallback.call(entry: entry)
    end
  end

  test "after the deadline the app writes whatever ChatGPT didn't" do
    entry = at_local_hour(7) { Entries::Open.call(user: @user, date: @user.today) }
    at_local_hour(User::CHATGPT_DEADLINE_HOUR) do
      assert_enqueued_with(job: GenerateEntryPromptsJob) { assert Prompts::Fallback.call(entry: entry) }
    end
  end

  test "pages opened after the deadline, or in app mode, generate right away" do
    at_local_hour(11) do
      assert_enqueued_jobs(1, only: GenerateEntryPromptsJob) { Entries::Open.call(user: @user, date: @user.today) }
    end
  end

  test "fills open slots in order, skips answered ones, and replaces on a repeat run" do
    entry = at_local_hour(7) { Entries::Open.call(user: @user, date: @user.today) }
    first, second = entry.entry_prompts.random.order(:position).to_a

    at_local_hour(8) do
      result = Prompts::Submit.call(user: @user, questions: [ "One?", "Two?", "Three?" ])
      assert_equal [ "Three?" ], result.ignored
      assert_equal %w[One? Two?], [ first.reload.body, second.reload.body ]
      assert first.from_chatgpt? && first.ready?

      first.update!(response: "Started answering")
      result = Prompts::Submit.call(user: @user, questions: [ "New two?" ])
      assert_equal "One?", first.reload.body
      assert_equal "New two?", second.reload.body
      assert_empty result.ignored
    end
  end

  test "a question can come with a message, which a repeat run replaces" do
    entry = at_local_hour(7) { Entries::Open.call(user: @user, date: @user.today) }
    first, second = entry.entry_prompts.random.order(:position).to_a

    at_local_hour(8) do
      Prompts::Submit.call(user: @user, questions: [ { "question" => "One?", "message" => "- A start\n- Another" }, "Two?" ])
      assert_equal [ "One?", "- A start\n- Another" ], [ first.reload.body, first.message ]
      assert_equal "", second.reload.message

      Prompts::Submit.call(user: @user, questions: [ "One again?", { "question" => "Two again?", "message" => "x" * 5_000 } ])
      assert_equal "", first.reload.message
      assert_equal Prompts::Submit::MAX_MESSAGE_LENGTH, second.reload.message.length

      result = Prompts::Submit.call(user: @user, questions: [ { "question" => "  ", "message" => "Lost" } ])
      assert_empty result.placed
    end
  end
end
