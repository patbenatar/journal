module Prompts
  # Hands a page's fresh questions that are still waiting for ChatGPT to the
  # app (GenerateEntryPromptsJob), once ChatGPT's deadline has passed or the
  # user stops using ChatGPT. Returns true if generation was queued.
  class Fallback
    def self.call(entry:)
      return false unless entry.entry_prompts.random.pending.from_chatgpt.exists?
      return false if entry.user.wait_for_chatgpt?(entry.date)

      GenerateEntryPromptsJob.perform_later(entry.id)
      true
    end
  end
end
