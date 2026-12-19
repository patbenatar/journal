# A fresh question ChatGPT carries forward from an earlier day keeps the day it
# was first asked (null means the page's own date).
class AddFirstAssignedOnToEntryPrompts < ActiveRecord::Migration[8.1]
  def change
    add_column :entry_prompts, :first_assigned_on, :date
  end
end
