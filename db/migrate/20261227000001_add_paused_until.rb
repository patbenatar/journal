# A question or renewal can be paused for a few days: until `paused_until` (the
# first day it's back), today's page doesn't show it unless it was already
# answered or done. It's still laid out on pages (ChatGPT can still fill it).
class AddPausedUntil < ActiveRecord::Migration[8.1]
  def change
    add_column :prompt_templates, :paused_until, :date
    add_column :renewals, :paused_until, :date
  end
end
