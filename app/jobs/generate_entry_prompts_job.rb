# Generates an entry's pending AI prompts. One run per entry at a time, so the
# morning job, opening the page, and "Try again" never double-generate.
class GenerateEntryPromptsJob < ApplicationJob
  queue_as :default
  limits_concurrency to: 1, key: ->(entry_id, *) { "entry-#{entry_id}" }, duration: 5.minutes

  def perform(entry_id, prompt_ids = nil)
    entry = Entry.find_by(id: entry_id)
    return unless entry

    Prompts::Generate.call(entry: entry, prompt_ids: prompt_ids)
  end
end
