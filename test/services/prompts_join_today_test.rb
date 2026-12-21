require "test_helper"

# A question added in Settings joins today's page at once (Prompts::JoinToday).
class PromptsJoinTodayTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = create_user
    @user.prompt_templates.create!(kind: "fixed", body: "How am I feeling?")
    @page = Entries::Open.call(user: @user, date: @user.today)
    travel 1.minute
  end

  def add(kind, body)
    @user.prompt_templates.create!(kind: kind, body: body).tap { |t| Prompts::JoinToday.call(t) }
  end

  def edit(template, **attrs)
    template.update!(attrs)
    Prompts::JoinToday.call(template)
  end

  def copy(template) = @page.entry_prompts.reload.find_by(prompt_template: template)

  test "an everyday question joins the end of today's page, once it has words" do
    template = add("fixed", "")
    assert_nil copy(template), "a blank one waits for its words"
    edit(template, body: "What did I learn today?")
    assert_equal "What did I learn today?", copy(template).body
    assert_equal @page.entry_prompts.maximum(:position), copy(template).position
  end

  test "until it's answered it follows Settings, then it's kept as written" do
    template = add("fixed", "What did I learn?")
    edit(template, body: "What did I learn today?")
    assert_equal "What did I learn today?", copy(template).body

    copy(template).update!(response: "That rest counts.")
    edit(template, body: "Something else")
    assert_equal "What did I learn today?", copy(template).body
    Prompts::JoinToday.call(template, removing: true)
    assert copy(template), "an answered question stays on the page"
  end

  test "removing or turning off an unanswered one takes it back off" do
    template = add("fixed", "What did I learn today?")
    edit(template, active: false)
    assert_nil copy(template)
    edit(template, active: true)
    assert copy(template)
    Prompts::JoinToday.call(template, removing: true)
    assert_nil copy(template)
  end

  test "questions that were already there when the page was laid out stay a snapshot" do
    template = @user.prompt_templates.fixed.first
    before = copy(template).body
    edit(template, body: "Changed later")
    assert_equal before, copy(template).body
    Prompts::JoinToday.call(template, removing: true)
    assert copy(template)
  end

  test "another day's page is left alone" do
    travel_to 2.days.from_now
    template = add("fixed", "Tomorrow's question")
    assert_nil copy(template)
  end

  test "a fresh question is written once its instruction stops changing" do
    template = add("random", "About sl")
    edit(template, body: "About sleep")
    slot = copy(template)
    assert slot.pending?
    assert_equal "About sleep", slot.instructions
    assert_enqueued_jobs 2, only: GenerateJoinedPromptJob

    perform_enqueued_jobs(only: GenerateJoinedPromptJob)
    slot.reload
    assert slot.ready?, "written by the app (the fallbacks, here)"
    assert slot.body.present?
  end
end
