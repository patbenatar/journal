# One journal page: a user's prompts and responses for a calendar day.
class Entry < ApplicationRecord
  belongs_to :user
  has_many :entry_prompts, -> { order(:position, :id) }, dependent: :delete_all, inverse_of: :entry
  has_many :entry_renewals, -> { order(:position, :id) }, dependent: :delete_all, inverse_of: :entry

  validates :date, presence: true, uniqueness: { scope: :user_id }
  validates :notes, length: { maximum: 200_000 }

  # What today's page shows: a question or renewal paused in Settings is left
  # out until its pause ends, unless it was already answered or done. Past
  # pages show everything they had. (Only the page in the apps changes;
  # ChatGPT still sees every question.)
  def shown_prompts
    return entry_prompts unless today?

    entry_prompts.reject { |p| p.prompt_template&.paused_on?(date) && !p.answered? }
  end

  def shown_renewals
    return entry_renewals unless today?

    entry_renewals.reject { |r| r.renewal&.paused_on?(date) && !r.done? }
  end

  def today?
    date == user.today
  end

  # The text the user has actually written on this page.
  def written_texts
    [ *entry_prompts.map(&:response), notes ].map(&:strip).reject(&:empty?)
  end
end
