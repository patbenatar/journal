# Writes the fresh question a Settings change just put on today's page
# (Prompts::JoinToday), once its instruction has stopped changing: each edit
# queues a run with the instruction it saw, and only the run whose
# instruction is still current writes.
class GenerateJoinedPromptJob < ApplicationJob
  queue_as :default
  limits_concurrency to: 1, key: ->(prompt_id, *) { "joined-#{prompt_id}" }, duration: 5.minutes

  def perform(prompt_id, instructions)
    prompt = EntryPrompt.find_by(id: prompt_id)
    return unless prompt&.pending? && prompt.instructions == instructions

    Prompts::Generate.call(entry: prompt.entry, prompt_ids: [ prompt.id ])
  end
end
