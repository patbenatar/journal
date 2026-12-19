module Prompts
  # Today's fresh questions, written by the user's ChatGPT scheduled task (via
  # the MCP tool submit_todays_questions). Questions fill the page's open fresh
  # slots in order — the random prompts the user hasn't started answering —
  # so a repeated run replaces rather than piles up. Questions beyond the open
  # slots are not added: the user's settings decide how many there are.
  #
  # Each question is a string, or a hash with:
  #   question     the question
  #   message      more to read about it (Markdown), opened from its card
  #   slot_id      the open slot to fill (its fresh-question setting's id);
  #                questions without one fill the remaining open slots in order
  #   carried_from an earlier question's id (the user's own) that this one
  #                carries forward: it keeps the day that one was first asked,
  #                and its message when none is given
  #
  # Nothing is saved unless the whole submission is valid (CarryError).
  class Submit
    MAX_LENGTH = 500
    MAX_MESSAGE_LENGTH = 4_000

    Question = Data.define(:body, :message, :slot_id, :carried_from)

    # slot_numbers maps each placed prompt's id to its 1-based open slot.
    Result = Data.define(:entry, :placed, :ignored, :slot_numbers)

    class CarryError < StandardError; end

    def self.call(user:, questions:)
      new(user, questions).call
    end

    def initialize(user, questions)
      @user = user
      @questions = Array(questions).filter_map { |q| self.class.question(q) }
    end

    def call
      entry = Entries::Open.call(user: @user, date: @user.today)
      slots = self.class.open_slots(entry)
      sources = carried_sources(entry)
      numbers = slots.each_with_index.to_h { |slot, i| [ slot.id, i + 1 ] }
      placements, ignored = place(slots)
      EntryPrompt.transaction do
        placements.each do |slot, question|
          source = sources[question.carried_from]
          message = question.message.nil? && source ? source.message : question.message.to_s
          slot.update!(body: question.body, message: message, status: "ready", source: "chatgpt",
                       first_assigned_on: source && (source.first_assigned_on || source.entry.date))
        end
      end
      placed = placements.map(&:first).sort_by { |slot| numbers.fetch(slot.id) }
      Result.new(entry: entry, placed: placed, ignored: ignored.map(&:body), slot_numbers: numbers.slice(*placed.map(&:id)))
    end

    # A Question from a string or a hash; nil if the question is empty. A
    # message left out is nil (a carried question then keeps its message).
    def self.question(item)
      fetch = ->(key) { item[key.to_s] || item[key] }
      body, message, slot_id, carried_from = item.is_a?(Hash) ? %i[question message slot_id carried_from].map(&fetch) : [ item, nil, nil, nil ]
      body = body.to_s.squish
      return if body.blank?

      Question.new(body: body.truncate(MAX_LENGTH), message: message&.to_s&.strip&.truncate(MAX_MESSAGE_LENGTH),
                   slot_id: slot_id, carried_from: carried_from)
    end

    def self.open_slots(entry)
      entry.entry_prompts.random.order(:position, :id).reject(&:answered?)
    end

    private

    # Questions naming an open slot take it; the rest fill the remaining open
    # slots in order. Returns [[slot, question]...] and the questions left over.
    def place(slots)
      free = slots.dup
      placements = []
      ignored = []
      targeted, rest = @questions.partition(&:slot_id)
      targeted.each do |question|
        slot = free.find { |s| s.prompt_template_id == question.slot_id }
        slot ? placements << [ free.delete(slot), question ] : ignored << question
      end
      rest.each do |question|
        slot = free.shift
        slot ? placements << [ slot, question ] : ignored << question
      end
      [ placements, ignored ]
    end

    # The earlier questions being carried forward, by id; only the user's own
    # from earlier days, with a question written.
    def carried_sources(entry)
      ids = @questions.filter_map(&:carried_from)
      return {} if ids.empty?

      found = EntryPrompt.joins(:entry).includes(:entry)
        .where(entries: { user_id: @user.id }).where(entries: { date: ...entry.date })
        .where(id: ids, status: "ready").where.not(body: "").index_by(&:id)
      missing = ids - found.keys
      raise CarryError, "carried_from #{missing.join(', ')} isn't a question from an earlier day of this journal." if missing.any?

      found
    end
  end
end
