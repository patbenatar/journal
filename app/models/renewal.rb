# One of the user's daily renewals (see the migration).
class Renewal < ApplicationRecord
  include Pausable
  MAX_EVERY = 30
  MAX_INSPIRATIONS = 200
  MAX_INSPIRATION_LENGTH = 1000
  MAX_MESSAGE_LENGTH = 20_000

  belongs_to :user
  has_many :entry_renewals, dependent: :nullify

  validates :name, length: { maximum: 200 }
  validates :message, length: { maximum: MAX_MESSAGE_LENGTH }
  validates :every_n_days, numericality: { only_integer: true, in: 1..MAX_EVERY }
  validate :inspirations_are_short_strings

  # Blank rows exist briefly while the user is typing a new one.
  scope :usable, -> { where.not(name: "") }

  before_validation :start_today, on: :create
  before_create :place_last
  # A new rhythm starts counting from today.
  before_update -> { self.starts_on = user.today }, if: :every_n_days_changed?

  # The ideas to pick from (blank rows exist while the user is typing).
  def ideas
    inspirations.map(&:strip).reject(&:empty?).uniq
  end

  def every_day?
    every_n_days == 1
  end

  def due_on?(date)
    Renewals::Schedule.due_on?(self, date)
  end

  # The next few days it's due, from `from` on (for Settings).
  def upcoming(from:, count: 3)
    (from..(from + MAX_EVERY * count)).lazy.select { |d| due_on?(d) }.first(count)
  end

  private

  def inspirations_are_short_strings
    unless inspirations.is_a?(Array) && inspirations.all?(String)
      errors.add(:inspirations, "must be a list of ideas")
      return
    end
    errors.add(:inspirations, "can have at most #{MAX_INSPIRATIONS} ideas") if inspirations.size > MAX_INSPIRATIONS
    errors.add(:inspirations, "are too long") if inspirations.any? { |i| i.length > MAX_INSPIRATION_LENGTH }
  end

  def start_today
    self.starts_on ||= user&.today
  end

  def place_last
    return if position.to_i.positive? || user.nil?

    self.position = (user.renewals.maximum(:position) || -1) + 1
  end
end
