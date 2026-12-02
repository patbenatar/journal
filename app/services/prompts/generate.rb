module Prompts
  # Fills in an entry's pending AI ("random") prompts with one OpenAI call, so
  # the model can make the day's prompts distinct from each other.
  #
  # Personalization comes from:
  #   * each template's instruction (what the user wants that prompt to be about)
  #   * the user's personal context (e.g. pasted from ChatGPT's memory)
  #   * optionally, what they've written recently (their own journal)
  #   * recently generated prompts, so it doesn't repeat itself
  #
  # Without an API key it fills each slot with a canned reflective prompt
  # (source "fallback") so the app works in development and tests. On an API
  # error the slots are marked failed and the UI offers "Try again".
  class Generate
    RECENT_DAYS = 14
    RECENT_CHARS = 8_000

    SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: [ "prompts" ],
      properties: {
        prompts: {
          type: "array",
          items: {
            type: "object",
            additionalProperties: false,
            required: [ "id", "prompt" ],
            properties: { id: { type: "integer" }, prompt: { type: "string" } }
          }
        }
      }
    }.freeze

    SYSTEM = <<~TEXT.freeze
      You write journaling prompts for one person's private daily journal.
      Each prompt is a single question or invitation, at most two sentences,
      written in the second person, warm but not saccharine, and specific
      enough to answer in a few minutes. Ground prompts in the person's
      current life when context is given, without quoting it back verbatim or
      sounding clinical. Never repeat or closely paraphrase a recent prompt.
      Follow each slot's instruction closely, and make the day's prompts
      clearly different from each other.
    TEXT

    FALLBACKS = [
      "What's been taking up the most space in your head lately, and what would it feel like to set it down for a moment?",
      "When did you feel most like yourself this week?",
      "What's one small thing you could do today that your future self would thank you for?",
      "What conversation have you been replaying, and what do you wish you'd said?",
      "Where did you notice tension today, and what was it trying to tell you?",
      "What are you avoiding right now, and what's the smallest step toward it?",
      "Who made your day a little better recently? What did they do?"
    ].freeze

    def self.call(entry:, prompt_ids: nil, client: OpenaiClient.new)
      new(entry, prompt_ids, client).call
    end

    def initialize(entry, prompt_ids, client)
      @entry = entry
      @user = entry.user
      @prompt_ids = prompt_ids
      @client = client
    end

    def call
      slots = pending_slots
      return if slots.empty?

      OpenaiClient.configured? ? generate(slots) : fill_with_fallbacks(slots)
    end

    private

    def pending_slots
      scope = @entry.entry_prompts.random.pending
      scope = scope.where(id: @prompt_ids) if @prompt_ids.present?
      scope.to_a
    end

    def generate(slots)
      result = @client.structured(instructions: SYSTEM, input: input_for(slots), schema: SCHEMA, name: "journal_prompts")
      by_id = Array(result["prompts"]).to_h { |p| [ p["id"].to_i, p["prompt"].to_s.strip ] }

      slots.each do |slot|
        text = by_id[slot.id]
        if text.present?
          finish(slot, status: "ready", source: "openai", body: text.truncate(2_000))
        else
          finish(slot, status: "failed")
        end
      end
    rescue OpenaiClient::Error => e
      Rails.logger.warn("Prompts::Generate failed for entry #{@entry.id}: #{e.message}")
      slots.each { |slot| finish(slot, status: "failed") }
    end

    # Only touch slots that are still pending — the user may have deleted one
    # or a concurrent run may have finished it.
    def finish(slot, **attrs)
      EntryPrompt.where(id: slot.id, status: "pending").update_all(attrs.merge(updated_at: Time.current))
    end

    def fill_with_fallbacks(slots)
      used = recent_prompts.to_set
      choices = FALLBACKS.reject { |p| used.include?(p) }.presence || FALLBACKS
      slots.each_with_index do |slot, i|
        finish(slot, status: "ready", source: "fallback", body: choices[(@entry.date.yday + i) % choices.size])
      end
    end

    def input_for(slots)
      sections = []
      sections << "Today is #{@entry.date.strftime('%A, %B %-d, %Y')}."
      if @user.personal_context.strip.present?
        sections << "What's going on in this person's life (their own notes):\n#{@user.personal_context.strip}"
      end
      if @user.use_recent_entries_for_prompts? && (recent = recent_writing).present?
        sections << "What they've written in their journal recently (newest first):\n#{recent}"
      end
      if (prompts = recent_prompts).any?
        sections << "Prompts they've been given recently (don't repeat these):\n#{prompts.map { |p| "- #{p}" }.join("\n")}"
      end
      sections << "Write one prompt for each slot below. Reply with the slot ids.\n" +
        slots.map { |s| "Slot #{s.id}: #{s.instructions.presence || 'A thoughtful reflective prompt.'}" }.join("\n")
      sections.join("\n\n")
    end

    def recent_entries
      @recent_entries ||= @user.entries
        .where(date: (@entry.date - RECENT_DAYS)...@entry.date)
        .order(date: :desc)
        .includes(:entry_prompts)
        .to_a
    end

    def recent_writing
      budget = RECENT_CHARS
      parts = []
      recent_entries.each do |entry|
        lines = entry.entry_prompts.select(&:answered?).map { |p| "Q: #{p.body}\nA: #{p.response.strip}" }
        lines << "General thoughts: #{entry.notes.strip}" if entry.notes.strip.present?
        next if lines.empty?

        chunk = "#{entry.date.strftime('%a %b %-d')}:\n#{lines.join("\n")}"
        break if budget <= 0

        parts << chunk.truncate(budget)
        budget -= chunk.length
      end
      parts.join("\n\n")
    end

    def recent_prompts
      @recent_prompts ||= EntryPrompt.joins(:entry)
        .where(entries: { user_id: @user.id, date: (@entry.date - 30)..@entry.date })
        .where(kind: "random", status: "ready")
        .where.not(body: "")
        .order("entries.date DESC")
        .limit(40)
        .pluck(:body)
    end
  end
end
