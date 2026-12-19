module Prompts
  # Replaces one question's message (more to read about it, Markdown) and
  # nothing else: the question, the answer, when it counted as done and every
  # other part of the page stay as they are. The question is never recreated.
  # Saving the same message again changes nothing, so retries are safe.
  # (MCP update_question_message.)
  class UpdateMessage
    MAX_LENGTH = PromptTemplate::MAX_MESSAGE_LENGTH

    Result = Data.define(:saved, :prompt, :changed, :reason)

    def self.call(user:, question_id:, message:, expected_question: nil)
      new(user, question_id, message, expected_question).call
    end

    def initialize(user, question_id, message, expected_question)
      @user = user
      @question_id = question_id
      @message = message.to_s.strip
      @expected = expected_question
    end

    def call
      prompt = EntryPrompt.joins(:entry).where(entries: { user_id: @user.id }).find_by(id: @question_id)
      return refuse(nil, "There's no question #{@question_id} in this journal.") unless prompt
      return refuse(prompt, "The message is #{@message.length} characters; the most is #{MAX_LENGTH}.") if @message.length > MAX_LENGTH

      prompt.with_lock do
        if !prompt.ready? || prompt.body.blank?
          refuse(prompt, "That question has no text yet (it's still being written), so it can't take a message.")
        elsif @expected && @expected.to_s.squish != prompt.body
          refuse(prompt, "The question has changed since you read it, so the message wasn't saved. Read it again and retry.")
        else
          prompt.message = @message
          changed = prompt.message_changed?
          prompt.save! if changed
          Result.new(saved: true, prompt: prompt, changed: changed, reason: nil)
        end
      end
    end

    private

    def refuse(prompt, reason)
      Result.new(saved: false, prompt: prompt, changed: false, reason: reason)
    end
  end
end
