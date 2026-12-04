# A one-time code handed to the client after the user allows access; it is
# exchanged (with the PKCE verifier) for tokens within a few minutes.
class OauthAuthorizationCode < ApplicationRecord
  TTL = 5.minutes

  belongs_to :user
  belongs_to :oauth_client

  # Returns [record, plaintext_code]. Only the digest is stored.
  def self.issue!(**attrs)
    code = SecureRandom.urlsafe_base64(32)
    [ create!(**attrs, code_digest: OauthToken.digest(code), expires_at: TTL.from_now), code ]
  end

  def self.find_by_code(code)
    find_by(code_digest: OauthToken.digest(code.to_s)) if code.present?
  end

  def usable?
    used_at.nil? && expires_at.future?
  end

  def verifier_matches?(verifier)
    return false if verifier.blank?

    expected = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier.to_s), padding: false)
    ActiveSupport::SecurityUtils.secure_compare(expected, code_challenge)
  end
end
