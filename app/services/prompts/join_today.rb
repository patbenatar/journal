module Prompts
  # A question added in Settings joins today's page straight away (once it has
  # words), so it can be answered today rather than tomorrow. Until it's
  # answered, today's copy follows Settings: edits change it, and blanking,
  # turning off or removing the question takes it back off the page.
  #
  # Only questions added after today's page was laid out are followed; the
  # rest of the page stays a snapshot. An answered copy is never touched.
  # A fresh question is written by the app a moment after its instruction
  # stops changing (GenerateJoinedPromptJob), even when ChatGPT writes the
  # morning's, so it doesn't wait for tomorrow's scheduled task.
  class JoinToday
    WRITE_AFTER = 4.seconds

    def self.call(template, removing: false)
      new(template, removing).call
    end

    def initialize(template, removing)
      @template = template
      @removing = removing
    end

    def call
      entry = @template.user.entries.find_by(date: @template.user.today)
      return unless entry && @template.created_at > entry.created_at

      copy = entry.entry_prompts.find_by(prompt_template_id: @template.id)
      return if copy && !untouched?(copy)

      if @removing || !@template.active? || @template.body.blank?
        copy&.destroy!
      elsif copy
        follow(copy)
      else
        add(entry)
      end
    end

    private

    def untouched?(copy)
      copy.fixed? ? !copy.answered? : copy.pending? || (copy.ready? && !copy.answered?)
    end

    def add(entry)
      if @template.fixed?
        entry.entry_prompts.create!(kind: "fixed", source: "template", body: @template.body, message: @template.message,
                                    prompt_template: @template)
      else
        write_soon(entry.entry_prompts.create!(kind: "random", status: "pending", source: "openai",
                                               instructions: @template.body, prompt_template: @template))
      end
    end

    def follow(copy)
      if @template.fixed?
        copy.update!(body: @template.body, message: @template.message)
      elsif copy.instructions != @template.body
        # A new instruction asks for a new question.
        copy.update!(instructions: @template.body, status: "pending", source: "openai", body: "")
        write_soon(copy)
      end
    end

    def write_soon(copy)
      GenerateJoinedPromptJob.set(wait: WRITE_AFTER).perform_later(copy.id, copy.instructions)
    end
  end
end
