require "test_helper"

class PromptsGenerateTest < ActiveSupport::TestCase
  setup do
    @user = create_user(personal_context: "Training for a marathon; stressed about a move.")
    @user.prompt_templates.random.delete_all
    @user.prompt_templates.create!(kind: "random", body: "About my body")
    @user.prompt_templates.create!(kind: "random", body: "About my relationships")
    @entry = Entries::Open.call(user: @user, date: Date.new(2026, 12, 2))
  end

  test "fills every pending slot from one OpenAI call, with personal context" do
    sent = nil
    stub = stub_openai_prompts { |body| sent = body }

    with_openai_key { Prompts::Generate.call(entry: @entry) }

    assert_requested stub, times: 1
    random = @entry.entry_prompts.reload.random
    assert random.all?(&:ready?)
    assert random.all?(&:from_openai?)
    assert_equal random.map { |p| "Prompt for slot #{p.id}" }, random.map(&:body)
    assert_includes sent["input"], "Training for a marathon"
    assert_includes sent["input"], "About my relationships"
    assert_equal "json_schema", sent.dig("text", "format", "type")
  end

  test "includes recent writing only when the user allows it" do
    previous = Entries::Open.call(user: @user, date: Date.new(2026, 12, 1))
    previous.update!(notes: "Slept terribly before the long run")
    sent = nil
    stub_openai_prompts { |body| sent = body }

    with_openai_key { Prompts::Generate.call(entry: @entry) }
    assert_includes sent["input"], "Slept terribly"

    @user.update!(use_recent_entries_for_prompts: false)
    other = Entries::Open.call(user: @user, date: Date.new(2026, 12, 3))
    with_openai_key { Prompts::Generate.call(entry: other) }
    assert_not_includes sent["input"], "Slept terribly"
  end

  test "marks slots failed when the API errors" do
    stub_request(:post, OpenaiClient::ENDPOINT.to_s).to_return(status: 500, body: "boom")

    with_openai_key { Prompts::Generate.call(entry: @entry) }

    assert @entry.entry_prompts.reload.random.all?(&:failed?)
  end

  test "falls back to built-in prompts without an API key" do
    with_openai_key(nil) { Prompts::Generate.call(entry: @entry) }

    random = @entry.entry_prompts.reload.random
    assert random.all? { |p| p.ready? && p.from_fallback? && p.body.present? }
    assert_equal random.size, random.map(&:body).uniq.size
  end

  test "only regenerates the requested slot" do
    stub_openai_prompts
    with_openai_key { Prompts::Generate.call(entry: @entry) }
    first, second = @entry.entry_prompts.reload.random.to_a
    second.update!(status: "pending", body: "")

    stub_openai_prompts([ { id: second.id, prompt: "A new one" } ])
    with_openai_key { Prompts::Generate.call(entry: @entry, prompt_ids: [ second.id ]) }

    assert_equal "Prompt for slot #{first.id}", first.reload.body
    assert_equal "A new one", second.reload.body
  end
end
