module Prompts
  # Questions ChatGPT adds to today's page beyond its fresh-question slots,
  # as the user's own + does (MCP add_todays_questions). Each lands at the
  # end of the page, as a question the user didn't write (kind custom,
  # source chatgpt), with an optional message to read from its card.
  #
  # A question already on today's page (same words, ignoring case and
  # spacing) isn't added again, so a retry doesn't pile up copies. At most
  # MAX_PER_DAY can be added a day. Nothing is saved unless every new one is.
  class Add
    MAX_PER_CALL = 5
    MAX_PER_DAY = 10

    Result = Data.define(:entry, :added, :already_there, :over_limit)

    def self.call(user:, questions:)
      new(user, questions).call
    end

    def initialize(user, questions)
      @user = user
      @questions = Array(questions).filter_map { |q| Submit.question(q) }.first(MAX_PER_CALL)
    end

    def call
      entry = Entries::Open.call(user: @user, date: @user.today)
      added = []
      already = []
      over = []
      entry.with_lock do
        prompts = entry.entry_prompts.reload.to_a
        seen = prompts.select(&:ready?).index_by { |p| self.class.key(p.body) }
        room = MAX_PER_DAY - prompts.count { |p| p.custom? && p.from_chatgpt? }
        @questions.each do |question|
          if (existing = seen[self.class.key(question.body)])
            already << existing
          elsif room <= 0
            over << question.body
          else
            prompt = entry.entry_prompts.create!(kind: "custom", source: "chatgpt", status: "ready",
                                                 body: question.body, message: question.message.to_s)
            seen[self.class.key(prompt.body)] = prompt
            added << prompt
            room -= 1
          end
        end
      end
      Result.new(entry: entry, added: added, already_there: already.uniq, over_limit: over)
    end

    def self.key(text)
      text.to_s.squish.downcase
    end
  end
end
