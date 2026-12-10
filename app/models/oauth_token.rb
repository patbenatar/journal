# A live connection between the user's journal and an OAuth client. Tokens are
# random strings; only their SHA-256 digests are stored. Refreshing rotates
# both tokens in place, so one row is one connection (listed in Settings).
class OauthToken < ApplicationRecord
  ACCESS_TTL = 1.hour
  # A scheduled task refreshes at least daily; an idle connection lapses.
  REFRESH_TTL = 180.days
  SCOPE = "journal".freeze

  belongs_to :user
  belongs_to :oauth_client

  scope :active, -> { where(revoked_at: nil).where("refresh_expires_at > ?", Time.current) }

  def self.digest(token)
    Digest::SHA256.hexdigest(token.to_s)
  end

  # Returns [record, token_response_hash].
  def self.issue!(user:, oauth_client:, scope:)
    token = new(user: user, oauth_client: oauth_client, scope: scope)
    [ token, token.rotate! ]
  end

  def self.authenticate(access_token)
    return if access_token.blank?

    token = active.find_by(access_digest: digest(access_token))
    token if token&.access_expires_at&.future?
  end

  # Why a bearer token was refused, for diagnostics: missing_token,
  # unknown_token, revoked_token, connection_expired or access_token_expired.
  def self.refusal_reason(access_token)
    return "missing_token" if access_token.blank?

    token = find_by(access_digest: digest(access_token))
    if token.nil? then "unknown_token"
    elsif token.revoked_at then "revoked_token"
    elsif token.refresh_expires_at.past? then "connection_expired"
    else "access_token_expired"
    end
  end

  # Why a refresh token was refused (see refusal_reason).
  def self.refresh_refusal_reason(refresh_token)
    return "missing_refresh_token" if refresh_token.blank?

    token = find_by(refresh_digest: digest(refresh_token))
    if token.nil? then "unknown_or_already_rotated"
    elsif token.revoked_at then "revoked_token"
    else "connection_expired"
    end
  end

  def self.find_for_refresh(refresh_token)
    active.find_by(refresh_digest: digest(refresh_token)) if refresh_token.present?
  end

  def rotate!
    access = SecureRandom.urlsafe_base64(32)
    refresh = SecureRandom.urlsafe_base64(32)
    update!(access_digest: OauthToken.digest(access), refresh_digest: OauthToken.digest(refresh),
            access_expires_at: ACCESS_TTL.from_now, refresh_expires_at: REFRESH_TTL.from_now)
    { access_token: access, token_type: "Bearer", expires_in: ACCESS_TTL.to_i, refresh_token: refresh, scope: scope }
  end

  def touch_used!
    update_column(:last_used_at, Time.current) if last_used_at.nil? || last_used_at < 5.minutes.ago
  end

  def revoke!
    update!(revoked_at: Time.current)
  end
end
