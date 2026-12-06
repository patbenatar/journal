# A signed-in device of the native app. The token is a random string handed
# to the app once; only its SHA-256 digest is stored. Signing out deletes it.
class ApiToken < ApplicationRecord
  belongs_to :user

  def self.digest(token)
    Digest::SHA256.hexdigest(token.to_s)
  end

  # Returns [record, token].
  def self.issue!(user:, name: "")
    token = SecureRandom.urlsafe_base64(32)
    [ create!(user: user, name: name.to_s.first(100), token_digest: digest(token)), token ]
  end

  def self.authenticate(token)
    find_by(token_digest: digest(token)) if token.present?
  end

  def touch_used!
    update_column(:last_used_at, Time.current) if last_used_at.nil? || last_used_at < 5.minutes.ago
  end
end
