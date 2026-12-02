# The user's configuration for what each day's page contains.
#   kind "fixed"  → `body` IS the prompt, copied onto every day's page.
#   kind "random" → `body` is the instruction for generating a fresh prompt
#                   each day ("something about my relationship with work…").
class CreatePromptTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :prompt_templates do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.text :body, null: false, default: ""
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :prompt_templates, [ :user_id, :kind, :position ]
    add_check_constraint :prompt_templates, "kind IN ('fixed', 'random')", name: "prompt_templates_kind_check"
  end
end
