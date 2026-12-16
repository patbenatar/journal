module Prompts
  # A message written for an everyday question in Settings shows on today's
  # page straight away, the way a renewal's does; earlier pages keep the one
  # they had (pages are snapshots).
  class ShareMessage
    def self.call(template)
      return unless template.fixed?

      entry = template.user.entries.find_by(date: template.user.today)
      return unless entry

      entry.entry_prompts.fixed.where(prompt_template: template).update_all(message: template.message, updated_at: Time.current)
    end
  end
end
