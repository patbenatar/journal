class CreateConnectorEvents < ActiveRecord::Migration[8.1]
  def change
    # A diagnostic trail of the ChatGPT connector: one row per OAuth token
    # request, MCP request and rejected bearer token. Never journal content,
    # questions or credentials; only what happened (see ConnectorEvent).
    create_table :connector_events do |t|
      t.references :user, foreign_key: { on_delete: :cascade }
      t.bigint :oauth_token_id, index: true
      t.string :kind, null: false
      t.string :name, null: false, default: ""
      t.string :outcome, null: false
      t.integer :duration_ms
      t.jsonb :detail, null: false, default: {}
      t.datetime :created_at, null: false, index: true
    end
  end
end
