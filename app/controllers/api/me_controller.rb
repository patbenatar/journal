module Api
  class MeController < BaseController
    def show
      render json: me_json
    end

    def update
      current_user.update!(params.expect(user: [ :time_zone, :personal_context, :use_recent_entries_for_prompts ]))
      render json: me_json
    end

    private

    def me_json
      {
        email: current_user.email,
        time_zone: current_user.time_zone,
        today: current_user.today.iso8601,
        personal_context: current_user.personal_context,
        use_recent_entries_for_prompts: current_user.use_recent_entries_for_prompts,
        ai_configured: OpenaiClient.configured?,
        csrf_token: form_authenticity_token
      }
    end
  end
end
