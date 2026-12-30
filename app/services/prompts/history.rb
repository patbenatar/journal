module Prompts
  # Every question assigned on each day from `from` to `to`, answered or not,
  # for ChatGPT to carry unanswered ones forward (MCP get_journal_questions).
  # It never returns the user's answers, only whether there is one.
  #
  # Pages are laid out every morning whether or not the user opens the app
  # (PrepareDailyEntriesJob), so a missed day still has its questions; a day
  # with no page had none assigned. Today's page is laid out if it isn't yet.
  class History
    KINDS = { "fixed" => "everyday", "random" => "fresh", "custom" => "own" }.freeze
    STATUSES = { "ready" => "ready", "pending" => "waiting", "failed" => "failed" }.freeze

    Day = Data.define(:date, :entry)

    def self.call(user:, from:, to:)
      new(user, from, to).call
    end

    def initialize(user, from, to)
      @user = user
      @from = from
      @to = to
    end

    # One Day per date in the range, oldest first; entry is nil for a day
    # with no page.
    def call
      Entries::Open.call(user: @user, date: @user.today) if (@from..@to).cover?(@user.today)
      entries = @user.entries.where(date: @from..@to).includes(:entry_prompts).index_by(&:date)
      (@from..@to).map { |date| Day.new(date: date, entry: entries[date]) }
    end

    # The JSON shape of one question (see Mcp::Server get_journal_questions).
    def self.question(prompt, position:, date:)
      written = prompt.ready? && prompt.body.present?
      {
        question_id: prompt.id,
        date: date.iso8601,
        slot_id: prompt.prompt_template_id,
        position: position,
        kind: prompt.custom? && prompt.from_chatgpt? ? "added" : KINDS.fetch(prompt.kind),
        instructions: prompt.random? ? prompt.instructions.presence : nil,
        question: written ? prompt.body : nil,
        message: written ? prompt.message.presence : nil,
        status: STATUSES.fetch(prompt.status),
        answered: prompt.answered?,
        done: prompt.done?,
        written_by: written_by(prompt),
        first_assigned_on: (prompt.first_assigned_on || date).iso8601,
        carried_forward: prompt.first_assigned_on.present? && prompt.first_assigned_on != date
      }
    end

    # chatgpt: ChatGPT submitted it. journal: the app wrote it. user: the user
    # did (an everyday question from Settings, or one they added to the page).
    def self.written_by(prompt)
      if prompt.from_chatgpt? then prompt.ready? ? "chatgpt" : nil
      elsif prompt.from_openai? || prompt.from_fallback? then prompt.ready? ? "journal" : nil
      else "user"
      end
    end
  end
end
