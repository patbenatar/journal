# An app the user can connect to their journal over OAuth (ChatGPT). See
# Oauth::ClientLookup for how clients are resolved.
class OauthClient < ApplicationRecord
  has_many :oauth_authorization_codes, dependent: :delete_all
  has_many :oauth_tokens, dependent: :delete_all

  validates :client_id, :name, presence: true

  def redirect_uri?(uri)
    redirect_uris.include?(uri)
  end
end
