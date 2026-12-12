# Ideas for a renewal ("what active grieving might look like today"): one is
# picked at random each time the renewal comes up and kept on that day's row
# (`entry_renewals.inspiration`), like the rest of a page, as a snapshot.
class AddInspirationsToRenewals < ActiveRecord::Migration[8.1]
  def change
    add_column :renewals, :inspirations, :jsonb, null: false, default: []
    add_column :entry_renewals, :inspiration, :string, null: false, default: ""
  end
end
