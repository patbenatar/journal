# Daily renewals: small self-care activities the user ticks off each day.
#   renewals         → the user's setup (Settings → Renewals). `every_n_days`
#                      1 means every day; N > 1 means once in every N-day
#                      window, on a day picked at random (Renewals::Schedule),
#                      counted from `starts_on`.
#   entry_renewals   → the snapshot on one day's page and whether it was done.
#                      Today's page follows the setup (Renewals::Sync); past
#                      pages keep what they had.
class CreateRenewals < ActiveRecord::Migration[8.1]
  def change
    create_table :renewals do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, null: false, default: ""
      t.integer :every_n_days, null: false, default: 1
      t.date :starts_on, null: false
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :renewals, [ :user_id, :position ]
    add_check_constraint :renewals, "every_n_days BETWEEN 1 AND 30", name: "renewals_every_n_days_check"

    create_table :entry_renewals do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :renewal, foreign_key: { on_delete: :nullify }
      t.string :name, null: false, default: ""
      t.integer :every_n_days, null: false, default: 1
      t.integer :position, null: false, default: 0
      t.datetime :completed_at
      t.timestamps
    end
    add_index :entry_renewals, [ :entry_id, :renewal_id ], unique: true
  end
end
