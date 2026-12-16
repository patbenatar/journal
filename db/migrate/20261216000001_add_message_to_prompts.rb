class AddMessageToPrompts < ActiveRecord::Migration[8.1]
  def change
    # More to read about a question (Markdown), opened from its card.
    add_column :prompt_templates, :message, :text, null: false, default: ""
    # The message as it was on that day's page; ChatGPT can write one for a fresh question.
    add_column :entry_prompts, :message, :text, null: false, default: ""
  end
end
