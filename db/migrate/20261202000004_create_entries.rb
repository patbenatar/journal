# One journal page per user per calendar day.
class CreateEntries < ActiveRecord::Migration[8.1]
  def change
    create_table :entries do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.date :date, null: false
      # The free-form "General thoughts" section of the day.
      t.text :notes, null: false, default: ""
      t.timestamps
    end
    add_index :entries, [ :user_id, :date ], unique: true
  end
end
