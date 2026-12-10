# One journal page: a user's prompts and responses for a calendar day.
class Entry < ApplicationRecord
  belongs_to :user
  has_many :entry_prompts, -> { order(:position, :id) }, dependent: :delete_all, inverse_of: :entry
  has_many :entry_renewals, -> { order(:position, :id) }, dependent: :delete_all, inverse_of: :entry

  validates :date, presence: true, uniqueness: { scope: :user_id }
  validates :notes, length: { maximum: 200_000 }

  # The text the user has actually written on this page.
  def written_texts
    [ *entry_prompts.map(&:response), notes ].map(&:strip).reject(&:empty?)
  end
end
