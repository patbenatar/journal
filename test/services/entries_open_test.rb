require "test_helper"

class EntriesOpenTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = create_user
    @user.prompt_templates.delete_all
    @user.prompt_templates.create!(kind: "random", body: "Something about work")
    @user.prompt_templates.create!(kind: "fixed", body: "Grateful for?")
    @user.prompt_templates.create!(kind: "fixed", body: "Inactive", active: false)
    @user.prompt_templates.create!(kind: "fixed", body: "")
  end

  test "lays out fixed prompts, then pending AI prompts, and queues generation" do
    entry = nil
    assert_enqueued_with(job: GenerateEntryPromptsJob) do
      entry = Entries::Open.call(user: @user, date: Date.new(2026, 12, 2))
    end

    prompts = entry.entry_prompts.to_a
    assert_equal %w[fixed random], prompts.map(&:kind)
    assert_equal "Grateful for?", prompts.first.body
    assert prompts.first.ready?
    assert prompts.last.pending?
    assert_equal "Something about work", prompts.last.instructions
  end

  test "returns the existing page without changing it" do
    date = Date.new(2026, 12, 2)
    first = Entries::Open.call(user: @user, date: date)
    @user.prompt_templates.create!(kind: "fixed", body: "Added later")

    again = Entries::Open.call(user: @user, date: date)
    assert_equal first.id, again.id
    assert_not_includes again.entry_prompts.map(&:body), "Added later"
  end

  test "editing a template never rewrites an existing page" do
    entry = Entries::Open.call(user: @user, date: Date.new(2026, 12, 2))
    @user.prompt_templates.find_by(body: "Grateful for?").update!(body: "Changed")
    assert_equal "Grateful for?", entry.reload.entry_prompts.first.body
  end
end
