# POSTs to the API may carry an `Idempotency-Key` header (the iOS app sends
# one with every queued create). The first successful response is kept; the
# same key from the same user gets it back without the work being done again.
module IdempotentCreates
  extend ActiveSupport::Concern

  included do
    around_action :replay_or_remember, if: -> { request.post? && idempotency_key.present? }
  end

  private

  def idempotency_key
    key = request.headers["Idempotency-Key"].to_s.strip
    key if key.present? && key.length <= ApiIdempotencyKey::MAX_KEY_LENGTH
  end

  def replay_or_remember
    return yield unless current_user

    if (seen = current_user.api_idempotency_keys.find_by(key: idempotency_key))
      response.headers["Idempotent-Replay"] = "true"
      return render(body: seen.body, status: seen.status, content_type: "application/json")
    end

    yield
    return unless response.successful?

    current_user.api_idempotency_keys.create!(key: idempotency_key, status: response.status, body: response.body.to_s, created_at: Time.current)
  rescue ActiveRecord::RecordNotUnique
    nil # the same request finished at the same moment; its response stands
  end
end
