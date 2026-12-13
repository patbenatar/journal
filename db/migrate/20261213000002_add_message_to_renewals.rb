class AddMessageToRenewals < ActiveRecord::Migration[8.1]
  def change
    # Longer words to read (Markdown), opened from the renewal on the day page.
    add_column :renewals, :message, :text, null: false, default: ""
    # The message as it was on that day's page (past pages are snapshots).
    add_column :entry_renewals, :message, :text, null: false, default: ""
  end
end
