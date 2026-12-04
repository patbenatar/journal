# The ChatGPT connector: an OAuth 2.1 authorization server (clients, one-time
# authorization codes, access/refresh tokens) guarding the /mcp endpoint, and
# the user's choice of who writes their fresh questions.
class AddChatgptConnector < ActiveRecord::Migration[8.1]
  def change
    # "app" (OpenAI, as soon as the page opens) or "chatgpt" (wait for the
    # user's ChatGPT scheduled task, then fall back to the app).
    add_column :users, :fresh_question_source, :string, null: false, default: "app"

    # client_id is either a URL to a Client ID Metadata Document (CIMD, how
    # ChatGPT identifies itself) or a random id from dynamic registration.
    create_table :oauth_clients do |t|
      t.string :client_id, null: false, index: { unique: true }
      t.string :name, null: false
      t.jsonb :redirect_uris, null: false, default: []
      t.boolean :registered, null: false, default: false # via /oauth/register
      t.datetime :fetched_at # CIMD documents are re-fetched daily
      t.timestamps
    end

    create_table :oauth_authorization_codes do |t|
      t.references :user, null: false, foreign_key: true
      t.references :oauth_client, null: false, foreign_key: true
      t.string :code_digest, null: false, index: { unique: true }
      t.string :redirect_uri, null: false
      t.string :code_challenge, null: false
      t.string :scope, null: false, default: ""
      t.string :resource
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.timestamps
    end

    # One row per connection; refresh rotates the digests in place.
    create_table :oauth_tokens do |t|
      t.references :user, null: false, foreign_key: true
      t.references :oauth_client, null: false, foreign_key: true
      t.string :access_digest, null: false, index: { unique: true }
      t.string :refresh_digest, null: false, index: { unique: true }
      t.string :scope, null: false, default: ""
      t.datetime :access_expires_at, null: false
      t.datetime :refresh_expires_at, null: false
      t.datetime :last_used_at
      t.datetime :revoked_at
      t.timestamps
    end
  end
end
