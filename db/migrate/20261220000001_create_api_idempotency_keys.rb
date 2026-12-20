# A create sent again by a client that never heard back (the iOS app's offline
# outbox retries) gets the first response instead of making a second record.
class CreateApiIdempotencyKeys < ActiveRecord::Migration[8.1]
  def change
    create_table :api_idempotency_keys do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :key, null: false
      t.integer :status, null: false
      t.text :body, null: false, default: ""
      t.datetime :created_at, null: false
    end
    add_index :api_idempotency_keys, [ :user_id, :key ], unique: true
    add_index :api_idempotency_keys, :created_at
  end
end
