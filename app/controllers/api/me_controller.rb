module Api
  class MeController < BaseController
    def show
      render json: me_json
    end

    def update
      current_user.update!(params.expect(user: [ :time_zone, :personal_context, :use_recent_entries_for_prompts, :fresh_question_source ]))
      # Switching away from ChatGPT: write anything still waiting for it.
      if current_user.saved_change_to_fresh_question_source? && (entry = current_user.entries.find_by(date: current_user.today))
        Prompts::Fallback.call(entry: entry)
      end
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
        fresh_question_source: current_user.fresh_question_source,
        chatgpt_deadline_hour: User::CHATGPT_DEADLINE_HOUR,
        mcp_url: "#{request.base_url}/mcp",
        connections: current_user.oauth_tokens.active.includes(:oauth_client).order(:created_at).map do |t|
          { id: t.id, name: t.oauth_client.name, connected_at: t.created_at, last_used_at: t.last_used_at }
        end,
        # Only the web app needs one; the native app sends a bearer token.
        csrf_token: bearer_token ? nil : form_authenticity_token
      }
    end
  end
end
