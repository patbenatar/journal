# What happened on the ChatGPT connector, kept for 90 days so a failed
# unattended run can be traced after the fact (pod logs don't survive a
# deploy). One row per OAuth token request, MCP request, or refused bearer
# token, also written to the log as one `[connector]` line.
#
# Rows hold outcomes, counts and opaque fingerprints only: never the user's
# writing, the questions ChatGPT sends, search terms, location or credentials.
#
#   kind     oauth | mcp | auth
#   name     grant type, JSON-RPC method, or tool name
#   outcome  ok | tool_error | error | <oauth error / refusal reason>
class ConnectorEvent < ApplicationRecord
  RETENTION = 90.days

  belongs_to :user, optional: true

  scope :recent, -> { order(created_at: :desc) }

  def self.record(kind:, outcome:, name: "", user: nil, oauth_token_id: nil, duration_ms: nil, **detail)
    detail = detail.compact
    Rails.logger.info(([ "[connector] kind=#{kind}", ("name=#{name}" if name.present?), "outcome=#{outcome}",
                         ("user=#{user.id}" if user), ("token=#{oauth_token_id}" if oauth_token_id),
                         ("ms=#{duration_ms}" if duration_ms) ] + detail.map { |k, v| "#{k}=#{v.to_s.inspect}" }).compact.join(" "))
    create!(kind: kind, name: name.to_s, outcome: outcome.to_s, user: user, oauth_token_id: oauth_token_id,
            duration_ms: duration_ms, detail: detail, created_at: Time.current)
  rescue StandardError => e
    # Diagnostics must never break the request they describe.
    Rails.logger.warn("[connector] couldn't record event: #{e.class}")
    nil
  end

  # A short, stable stand-in for an opaque id (ChatGPT's session or subject),
  # so runs can be told apart and matched without storing the id itself.
  def self.fingerprint(value)
    Digest::SHA256.hexdigest(value.to_s)[0, 10] if value.present?
  end

  def self.prune
    where(created_at: ...RETENTION.ago).in_batches.delete_all
  end
end
