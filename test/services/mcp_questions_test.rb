require "test_helper"

# Carrying unanswered questions forward (get_journal_questions,
# submit_todays_questions with carried_from / slot_id) and changing only a
# question's message (update_question_message), through the MCP server.
class McpQuestionsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  MONDAY = Date.new(2026, 12, 14)

  setup do
    @user = create_user(fresh_question_source: "chatgpt")
    @user.prompt_templates.create!(kind: "random", body: "About work")
    @user.prompt_templates.create!(kind: "random", body: "About rest")
    @server = Mcp::Server.new(@user)
  end

  # The tool's result as JSON would carry it: { "data" => …, "error" => bool }.
  def tool(name, arguments = {})
    result = @server.handle({ "jsonrpc" => "2.0", "id" => 1, "method" => "tools/call",
                              "params" => { "name" => name, "arguments" => arguments.deep_stringify_keys } })
    result = JSON.parse(result.to_json).fetch("result")
    { "data" => result["structuredContent"], "error" => result["isError"] == true, "text" => result["content"].first["text"] }
  end

  def on(date, hour: 7, &)
    travel_to(@user.zone.local(date.year, date.month, date.day, hour, 30), &)
  end

  def fresh(day) = day["questions"].select { |q| q["kind"] == "fresh" }
  def page(date) = @user.entries.find_by!(date: date)

  LINKED = "## Where to start\n\n- Name **one** small thing.\n- Read [a short piece](https://example.com/rest?a=1&b=2).\n\n> Go gently."

  test "Monday's unanswered fresh questions carry forward to Tuesday with their whole message" do
    monday = on(MONDAY) do
      saved = tool("submit_todays_questions", questions: [
        { question: "What would rest look like today?", message: LINKED },
        "Where did your attention go?",
        { question: "What are you carrying?", message: "A quote:\n\n> Put it down for a minute." }
      ])["data"]
      assert_equal [ "saved", 3 ], saved.values_at("status", "saved")
      assert_equal page(MONDAY).entry_prompts.random.order(:position).map(&:id), saved["question_ids"]
      assert_equal page(MONDAY).entry_prompts.random.order(:position).map(&:prompt_template_id), saved["slot_ids"]

      # The user answers only the second.
      page(MONDAY).entry_prompts.find(saved["question_ids"][1]).tap { |p| p.mark_done(true) }.update!(response: "Mostly on the inbox")
      saved
    end

    on(MONDAY + 1) do
      day = tool("get_journal_questions", from: MONDAY.iso8601)["data"]["days"].sole
      assert_equal [ MONDAY.iso8601, true ], day.values_at("date", "has_page")
      assert_equal day["questions"].count { |q| !q["answered"] }, day["unanswered"]
      questions = fresh(day)
      assert_equal monday["question_ids"], questions.map { |q| q["question_id"] }
      assert_equal [ false, true, false ], questions.map { |q| q["answered"] }
      assert_equal [ LINKED, nil, "A quote:\n\n> Put it down for a minute." ], questions.map { |q| q["message"] }
      assert_equal %w[chatgpt chatgpt chatgpt], questions.map { |q| q["written_by"] }
      assert_equal [ "About work", "About rest" ], questions.last(2).map { |q| q["instructions"] }
      assert questions.all? { |q| q["first_assigned_on"] == MONDAY.iso8601 && !q["carried_forward"] }
      assert day["questions"].none? { |q| q.key?("answer") || q.key?("response") }, "answers are never returned"

      # Carry the two unanswered ones forward into the slots they came from.
      unanswered = questions.reject { |q| q["answered"] }
      carried = tool("submit_todays_questions", questions: unanswered.map { |q| { question: q["question"], carried_from: q["question_id"], slot_id: q["slot_id"] } })["data"]
      assert_equal [ "saved", 2 ], carried.values_at("status", "saved")
      assert_equal unanswered.map { |q| q["slot_id"] }, carried["slot_ids"]

      today = fresh(tool("get_journal_questions", from: (MONDAY + 1).iso8601)["data"]["days"].sole)
      moved = today.select { |q| q["carried_forward"] }
      assert_equal unanswered.map { |q| q.values_at("question", "message", "slot_id") }, moved.map { |q| q.values_at("question", "message", "slot_id") }
      assert moved.all? { |q| q["first_assigned_on"] == MONDAY.iso8601 && q["date"] == (MONDAY + 1).iso8601 }

      # Monday's page is untouched.
      assert_equal "Mostly on the inbox", page(MONDAY).entry_prompts.find(monday["question_ids"][1]).response
      assert_equal 3, page(MONDAY).entry_prompts.random.count
    end
  end

  test "carrying forward keeps the first day across several hops, and only from this journal's earlier days" do
    first = on(MONDAY) { tool("submit_todays_questions", questions: [ { question: "Still here?", message: "First" } ])["data"]["question_ids"].first }
    second = on(MONDAY + 1) { tool("submit_todays_questions", questions: [ { question: "Still here?", carried_from: first } ])["data"]["question_ids"].first }
    on(MONDAY + 2) do
      tool("submit_todays_questions", questions: [ { question: "Still here?", carried_from: second, message: "A new message" } ])
      q = fresh(tool("get_journal_questions", from: (MONDAY + 2).iso8601)["data"]["days"].sole).first
      assert_equal [ MONDAY.iso8601, true, "A new message" ], q.values_at("first_assigned_on", "carried_forward", "message")

      today_id = q["question_id"]
      other = create_user
      theirs = Entries::Open.call(user: other, date: MONDAY).entry_prompts.first.id
      [ theirs, today_id, 0 ].each do |id|
        refused = tool("submit_todays_questions", questions: [ { question: "Taken?", carried_from: id } ])
        assert refused["error"], "carried_from #{id} is refused"
        assert_equal [ "not_saved", 0 ], refused["data"].values_at("status", "saved")
      end
      assert_equal "Still here?", page(MONDAY + 2).entry_prompts.find(today_id).body, "a refused submission saves nothing"

      # Replacing it with a question of its own clears where it came from.
      tool("submit_todays_questions", questions: [ "Something new?" ])
      q = fresh(tool("get_journal_questions", from: (MONDAY + 2).iso8601)["data"]["days"].sole).first
      assert_equal [ "Something new?", nil, (MONDAY + 2).iso8601, false ], q.values_at("question", "message", "first_assigned_on", "carried_forward")
    end
  end

  test "missed days still show what was assigned; a day with no page is told apart" do
    @user.prompt_templates.fixed.first.update!(message: "**Breathe** first.")
    on(MONDAY) { tool("submit_todays_questions", questions: [ { question: "One?", message: "M1" }, "Two?", "Three?" ]) }
    # The morning job lays out each day's page whether or not the user comes.
    [ MONDAY + 1, MONDAY + 2 ].each { |d| on(d, hour: 12) { PrepareDailyEntriesJob.perform_now } }
    @user.entries.find_by!(date: MONDAY + 2).entry_prompts.random.first.update!(status: "failed")

    on(MONDAY + 4) do
      days = tool("get_journal_questions", from: MONDAY.iso8601, to: (MONDAY + 3).iso8601)["data"]["days"]
      assert_equal (MONDAY..MONDAY + 3).map(&:iso8601), days.map { |d| d["date"] }
      assert_equal [ true, true, true, false ], days.map { |d| d["has_page"] }
      assert_equal [], days.last["questions"]
      assert_match "no questions were assigned", days.last["note"]

      monday = days.first
      assert_equal monday["questions"].size, monday["unanswered"], "nothing was written, but every question is listed"
      assert_equal (1..monday["questions"].size).to_a, monday["questions"].map { |q| q["position"] }
      everyday = monday["questions"].select { |q| q["kind"] == "everyday" }
      assert_equal User::DEFAULT_FIXED_PROMPTS, everyday.map { |q| q["question"] }
      assert_equal [ "**Breathe** first.", "user" ], everyday.first.values_at("message", "written_by")
      assert everyday.none? { |q| q.key?("instructions") }

      # Tuesday's fresh questions waited for the app, which hadn't run yet.
      assert_equal %w[waiting waiting waiting], fresh(days[1]).map { |q| q["status"] }
      assert fresh(days[1]).none? { |q| q.key?("question") || q.key?("written_by") }
      assert_equal "failed", fresh(days[2]).first["status"]
    end
  end

  test "today is included, answered questions too; ranges are checked" do
    on(MONDAY) do
      id = tool("submit_todays_questions", questions: [ "Today?" ])["data"]["question_ids"].first
      page(MONDAY).entry_prompts.find(id).update!(response: "Yes")
      own = page(MONDAY).entry_prompts.create!(kind: "custom", source: "user", body: "My own question?")

      day = tool("get_journal_questions", from: MONDAY.iso8601)["data"]["days"].sole
      assert_equal true, day["questions"].find { |q| q["question_id"] == id }["answered"]
      assert_equal [ "own", nil, "user" ], day["questions"].find { |q| q["question_id"] == own.id }.values_at("kind", "slot_id", "written_by")

      assert tool("get_journal_questions", from: (MONDAY + 1).iso8601)["error"], "not past today"
      assert tool("get_journal_questions", from: MONDAY.iso8601, to: (MONDAY - 1).iso8601)["error"]
      assert tool("get_journal_questions", from: (MONDAY - 31).iso8601, to: MONDAY.iso8601)["error"]
      assert tool("get_journal_questions", from: "Monday")["error"]
      assert tool("get_journal_questions")["error"]
    end
  end

  test "a fresh day's page is laid out when today is asked for" do
    on(MONDAY) do
      assert_difference -> { @user.entries.count }, 1 do
        day = tool("get_journal_questions", from: MONDAY.iso8601)["data"]["days"].sole
        assert_equal [ true, 3 ], [ day["has_page"], fresh(day).size ]
      end
    end
  end

  test "updating a message changes nothing else, is safe to retry and checks what it's given" do
    question, done_at = on(MONDAY) do
      id = tool("submit_todays_questions", questions: [ "What did you leave unsaid?" ])["data"]["question_ids"].first
      prompt = page(MONDAY).entry_prompts.find(id)
      prompt.mark_done(true)
      prompt.update!(response: "Thank you, to my sister")
      [ prompt.reload, prompt.completed_at ]
    end

    on(MONDAY + 3) do
      before = question.attributes.except("message", "updated_at")
      long = "#{LINKED}\n\n#{'Some more to read. ' * 300}".strip
      assert long.length > Prompts::Submit::MAX_MESSAGE_LENGTH

      saved = tool("update_question_message", question_id: question.id, message: "\n#{long}\n\n", question: "What did you leave unsaid?")
      assert_not saved["error"]
      assert_equal [ "saved", question.id, MONDAY.iso8601, "What did you leave unsaid?", long, true ],
                   saved["data"].values_at("status", "question_id", "date", "question", "saved_message", "changed")
      assert_equal saved["data"], JSON.parse(saved["text"])
      question.reload
      assert_equal before, question.attributes.except("message", "updated_at")
      assert_equal done_at.to_i, question.completed_at.to_i
      assert_equal long, fresh(tool("get_journal_questions", from: MONDAY.iso8601)["data"]["days"].sole).first["message"]

      again = tool("update_question_message", question_id: question.id, message: long)["data"]
      assert_equal [ "saved", false, long ], again.values_at("status", "changed", "saved_message")

      # Refusals change nothing and say why.
      stale = tool("update_question_message", question_id: question.id, message: "x", question: "Another question?")
      assert stale["error"]
      assert_equal [ "not_saved", long ], stale["data"].values_at("status", "saved_message")
      assert_match "has changed", stale["data"]["note"]
      too_long = tool("update_question_message", question_id: question.id, message: "x" * (Prompts::UpdateMessage::MAX_LENGTH + 1))
      assert_equal "not_saved", too_long["data"]["status"]
      theirs = Entries::Open.call(user: create_user, date: MONDAY).entry_prompts.fixed.first
      other = tool("update_question_message", question_id: theirs.id, message: "Mine now")
      assert_equal [ "not_saved", theirs.id ], other["data"].values_at("status", "question_id")
      assert_not other["data"].key?("question")
      assert_equal "", theirs.reload.message
      assert tool("update_question_message", question_id: "#{question.id}", message: "x")["error"]
      assert tool("update_question_message", question_id: question.id)["error"]
      waiting = Entries::Open.call(user: @user, date: MONDAY + 3).entry_prompts.random.first
      assert_equal "not_saved", tool("update_question_message", question_id: waiting.id, message: "Too soon")["data"]["status"]
      assert_equal long, question.reload.message

      # An empty message removes it.
      cleared = tool("update_question_message", question_id: question.id, message: "")["data"]
      assert_equal [ "saved", "" ], cleared.values_at("status", "saved_message")
      assert_nil fresh(tool("get_journal_questions", from: MONDAY.iso8601)["data"]["days"].sole).first["message"]
      assert_equal "Thank you, to my sister", question.reload.response
    end
  end

  test "slot ids stay with their setting when the order changes" do
    work = @user.prompt_templates.find_by!(body: "About work")
    rest = @user.prompt_templates.find_by!(body: "About rest")
    monday = on(MONDAY) do
      tool("submit_todays_questions", questions: [ "A?", "Work?", "Rest?" ])
      fresh(tool("get_journal_questions", from: MONDAY.iso8601)["data"]["days"].sole)
    end
    assert_equal [ work.id, rest.id ], monday.last(2).map { |q| q["slot_id"] }

    # The user puts rest before work.
    rest.update!(position: 0)
    @user.prompt_templates.random.where.not(id: [ work.id, rest.id ]).update_all(position: 1)
    work.update!(position: 2)
    on(MONDAY + 1) do
      slots = tool("get_todays_questions")["data"]["open_slots"]
      assert_equal rest.id, slots.first["slot_id"]
      assert_equal Entries::Open.call(user: @user, date: MONDAY + 1).entry_prompts.random.order(:position).map(&:id), slots.map { |s| s["question_id"] }

      worked = monday.find { |q| q["slot_id"] == work.id }
      saved = tool("submit_todays_questions", questions: [ { question: worked["question"], slot_id: work.id, carried_from: worked["question_id"] } ])["data"]
      assert_equal [ [ work.id ], [ slots.index { |s| s["slot_id"] == work.id } + 1 ] ], saved.values_at("slot_ids", "slots")
      assert_equal "Work?", page(MONDAY + 1).entry_prompts.random.find_by!(prompt_template: work).body
      assert page(MONDAY + 1).entry_prompts.random.where.not(prompt_template: work).all?(&:pending?), "other slots stay open"

      # A slot that's already answered, or isn't today's, isn't filled.
      page(MONDAY + 1).entry_prompts.random.find_by!(prompt_template: work).update!(response: "Answered")
      missed = tool("submit_todays_questions", questions: [ { question: "Work again?", slot_id: work.id } ])
      assert missed["error"]
      assert_equal "Work?", page(MONDAY + 1).entry_prompts.random.find_by!(prompt_template: work).body
      partly = tool("submit_todays_questions", questions: [ { question: "Nowhere?", slot_id: 0 }, "Somewhere?" ])["data"]
      assert_equal [ 1, [ "Nowhere?" ] ], partly.values_at("saved", "not_saved")
    end
  end

  test "a question paused in Settings is still an open slot for ChatGPT to fill" do
    work = @user.prompt_templates.find_by!(body: "About work")
    on(MONDAY) do
      work.update!(paused_until: MONDAY + 3)
      slots = tool("get_todays_questions")["data"]["open_slots"]
      assert_includes slots.map { |s| s["slot_id"] }, work.id
      saved = tool("submit_todays_questions", questions: [ { question: "What is work asking of you?", slot_id: work.id } ])["data"]
      assert_equal [ work.id ], saved["slot_ids"]
      assert_not page(MONDAY).shown_prompts.map(&:prompt_template_id).include?(work.id), "though the apps don't show it"
    end
  end
end
