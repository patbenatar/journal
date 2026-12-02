module Api
  # The user's daily-page setup (Settings → Daily prompts). Changes apply to
  # pages created from now on; existing pages keep their snapshot.
  class PromptTemplatesController < BaseController
    def index
      render json: { prompt_templates: current_user.prompt_templates.map { |t| json(t) } }
    end

    def create
      template = current_user.prompt_templates.create!(params.expect(prompt_template: [ :kind, :body ]))
      render json: json(template), status: :created
    end

    def update
      template = current_user.prompt_templates.find(params[:id])
      template.update!(params.expect(prompt_template: [ :body, :active ]))
      render json: json(template)
    end

    def destroy
      current_user.prompt_templates.find(params[:id]).destroy!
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
      template.slice(:id, :kind, :body, :active, :position)
    end
  end
end
