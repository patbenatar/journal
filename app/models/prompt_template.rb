# A line of the user's daily-page configuration. See the migration for kinds.
class PromptTemplate < ApplicationRecord
  include Pausable
  KINDS = %w[fixed random].freeze

  belongs_to :user

  enum :kind, KINDS.index_by(&:itself), validate: true

  MAX_MESSAGE_LENGTH = 20_000

  validates :body, length: { maximum: 2_000 }
  validates :message, length: { maximum: MAX_MESSAGE_LENGTH }

  scope :active, -> { where(active: true) }
  # Blank rows exist briefly while the user is typing a new one (autosave), and
  # are never copied onto a page.
  scope :usable, -> { active.where.not(body: "") }

  before_create :place_last

  private

  def place_last
    return if position.to_i.positive? || user.nil?

    self.position = (user.prompt_templates.where(kind: kind).maximum(:position) || -1) + 1
  end
end
