module Api
  # The user's daily-page setup (Settings → Daily prompts). Changes apply to
  # pages created from now on; existing pages keep their snapshot, except that
  # a question's message also reaches today's page (Prompts::ShareMessage),
  # and a question added today joins today's page (Prompts::JoinToday).
  class PromptTemplatesController < BaseController
    def index
      render json: { prompt_templates: current_user.prompt_templates.map { |t| json(t) } }
    end

    def create
      template = current_user.prompt_templates.create!(params.expect(prompt_template: [ :kind, :body, :message ]))
      Prompts::JoinToday.call(template)
      render json: json(template), status: :created
    end

    def update
      template = current_user.prompt_templates.find(params[:id])
      template.update!(params.expect(prompt_template: [ :body, :active, :message, :paused_until ]))
      Prompts::ShareMessage.call(template) if template.saved_change_to_message?
      Prompts::JoinToday.call(template) if template.saved_changes.keys.intersect?(%w[body active message])
      render json: json(template)
    end

    def destroy
      template = current_user.prompt_templates.find(params[:id])
      Prompts::JoinToday.call(template, removing: true)
      template.destroy!
      head :no_content
    end

    # POST /api/prompt_templates/reorder { ids: [...] } — positions follow the
    # given order (ids are scoped to the user; unknown ids are ignored).
    def reorder
      ids = Array(params.expect(ids: [])).map(&:to_i)
      templates = current_user.prompt_templates.where(id: ids).index_by(&:id)
      PromptTemplate.transaction do
        ids.each_with_index { |id, i| templates[id]&.update_columns(position: i, updated_at: Time.current) }
      end
      index
    end

    private

    def json(template)
      template.slice(:id, :kind, :body, :message, :active, :position)
        # Paused until this day (the first it's back); nil once it's over.
        .merge(paused_until: (template.paused_until.iso8601 if template.paused_on?(current_user.today)))
    end
  end
end
