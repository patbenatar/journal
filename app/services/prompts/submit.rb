module Prompts
  # Today's fresh questions, written by the user's ChatGPT scheduled task (via
  # the MCP tool submit_todays_questions). Questions fill the page's open fresh
  # slots in order — the random prompts the user hasn't started answering —
  # so a repeated run replaces rather than piles up. Questions beyond the open
  # slots are not added: the user's settings decide how many there are.
  class Submit
    MAX_LENGTH = 500

    # slot_numbers maps each placed prompt's id to its 1-based open slot.
    Result = Data.define(:entry, :placed, :ignored, :slot_numbers)

    def self.call(user:, questions:)
      new(user, questions).call
    end

    def initialize(user, questions)
      @user = user
      @questions = Array(questions).map { |q| q.to_s.squish }.reject(&:blank?).map { |q| q.truncate(MAX_LENGTH) }
    end

    def call
      entry = Entries::Open.call(user: @user, date: @user.today)
      slots = self.class.open_slots(entry)
      placed = []
      numbers = {}
      EntryPrompt.transaction do
        slots.zip(@questions).each_with_index do |(slot, question), i|
          next unless question

          slot.update!(body: question, status: "ready", source: "chatgpt")
          placed << slot
          numbers[slot.id] = i + 1
        end
      end
      Result.new(entry: entry, placed: placed, ignored: @questions.drop(slots.size), slot_numbers: numbers)
    end

    def self.open_slots(entry)
      entry.entry_prompts.random.order(:position, :id).reject(&:answered?)
    end
  end
end
