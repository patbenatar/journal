# When a question counts as answered on the day's horizon line. The page
# decides (a few words, then a pause, a fold or leaving); erasing the answer
# clears it. Answers written before this existed count as done.
class AddCompletedAtToEntryPrompts < ActiveRecord::Migration[8.1]
  def up
    add_column :entry_prompts, :completed_at, :datetime
    execute "UPDATE entry_prompts SET completed_at = updated_at WHERE btrim(response) <> ''"
  end

  def down
    remove_column :entry_prompts, :completed_at
  end
end
