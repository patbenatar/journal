module Api
  class EntryPromptsController < BaseController
    # POST /api/entries/:date/prompts — add an ad-hoc prompt to that day.
    def create
      entry = current_user.entries.find_by!(date: parse_date(params[:date]))
      prompt = entry.entry_prompts.create!(kind: "custom", source: "user", body: params.dig(:entry_prompt, :body).to_s)
      render json: EntryPresenter.prompt(prompt), status: :created
    end

    # Responses can be edited on any prompt; the prompt text itself only on
    # ones the user wrote (not ones ChatGPT added). `done` says the answer now
    # counts on the day's line.
    def update
      prompt = find_prompt
      permitted = prompt.custom? && !prompt.from_chatgpt? ? [ :response, :body, :done ] : [ :response, :done ]
      attrs = params.expect(entry_prompt: permitted)
      done = attrs.delete(:done)
      prompt.assign_attributes(attrs)
      prompt.mark_done(ActiveModel::Type::Boolean.new.cast(done)) unless done.nil?
      prompt.save!
      render json: { id: prompt.id, updated_at: prompt.updated_at, done: prompt.done?, completed_at: prompt.completed_at }
    end

    def destroy
      find_prompt.destroy!
      head :no_content
    end

    # Asks the AI for a different prompt in this slot.
    def regenerate
      prompt = find_prompt
      return render(json: { error: "not_random" }, status: :unprocessable_content) unless prompt.random?

      prompt.update!(status: "pending", body: "", message: "", first_assigned_on: nil, source: "openai")
      GenerateEntryPromptsJob.perform_later(prompt.entry_id, [ prompt.id ])
      render json: EntryPresenter.prompt(prompt)
    end

    private

    def find_prompt
      EntryPrompt.joins(:entry).where(entries: { user_id: current_user.id }).find(params[:id])
    end
  end
end
