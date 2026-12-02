class DeviseCreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      ## Database authenticatable
      t.string :email,              null: false, default: ""
      t.string :encrypted_password, null: false, default: ""

      ## Recoverable
      t.string   :reset_password_token
      t.datetime :reset_password_sent_at

      ## Rememberable
      t.datetime :remember_created_at

      # IANA zone (e.g. "America/Los_Angeles"). Decides which calendar day is
      # "today" for the user; the web app keeps it in sync with the device.
      t.string :time_zone, null: false, default: "America/Los_Angeles"

      # Free-form "what's going on in my life" notes that personalize the AI
      # prompts (e.g. pasted from what ChatGPT remembers about the user).
      t.text :personal_context, null: false, default: ""

      # Whether recent journal responses are sent along as context when
      # generating AI prompts.
      t.boolean :use_recent_entries_for_prompts, null: false, default: true

      t.timestamps null: false
    end

    add_index :users, :email,                unique: true
    add_index :users, :reset_password_token, unique: true
  end
end
