# A prompt on a specific day's page plus the user's response. Prompts are
# snapshotted from the templates when the page is created, so editing the
# templates later never rewrites past pages.
#
#   kind   fixed | random | custom (added ad hoc on the day)
#   status ready | pending (AI prompt not generated yet) | failed
#   source where the prompt text came from: template | openai | fallback |
#          user | chatgpt (reserved for the ChatGPT/MCP integration — PLAN.md)
class CreateEntryPrompts < ActiveRecord::Migration[8.1]
  def change
    create_table :entry_prompts do |t|
      t.references :entry, null: false, foreign_key: { on_delete: :cascade }
      t.references :prompt_template, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false
      t.string :status, null: false, default: "ready"
      t.string :source, null: false, default: "template"
      t.text :body, null: false, default: ""
      # For random prompts: the instruction it was generated from (snapshot).
      t.text :instructions, null: false, default: ""
      t.text :response, null: false, default: ""
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_check_constraint :entry_prompts, "kind IN ('fixed', 'random', 'custom')", name: "entry_prompts_kind_check"
    add_check_constraint :entry_prompts, "status IN ('ready', 'pending', 'failed')", name: "entry_prompts_status_check"
  end
end
