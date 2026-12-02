module Entries
  # Returns the user's page for `date`, laying it out on first open: the
  # active fixed prompts are copied verbatim, and each active random template
  # becomes a pending prompt that GenerateEntryPromptsJob fills in. Templates
  # are snapshotted, so later template edits never rewrite existing pages.
  class Open
    def self.call(user:, date:)
      new(user, date).call
    end

    def initialize(user, date)
      @user = user
      @date = date
    end

    def call
      existing = @user.entries.find_by(date: @date)
      return existing if existing

      entry = Entry.transaction { build_page }
      GenerateEntryPromptsJob.perform_later(entry.id) if entry.entry_prompts.any?(&:pending?)
      entry
    rescue ActiveRecord::RecordNotUnique
      # Another request (or the morning job) laid the page out first.
      @user.entries.find_by!(date: @date)
    end

    private

    def build_page
      entry = @user.entries.create!(date: @date)
      templates = @user.prompt_templates.usable.to_a
      position = 0

      templates.select(&:fixed?).each do |template|
        entry.entry_prompts.create!(kind: "fixed", source: "template", body: template.body,
                                    prompt_template: template, position: position += 1)
      end
      templates.select(&:random?).each do |template|
        entry.entry_prompts.create!(kind: "random", status: "pending", source: "openai",
                                    instructions: template.body, prompt_template: template,
                                    position: position += 1)
      end
      entry.entry_prompts.reset
      entry
    end
  end
end
