# One of the user's daily renewals (see the migration).
class Renewal < ApplicationRecord
  MAX_EVERY = 30

  belongs_to :user
  has_many :entry_renewals, dependent: :nullify

  validates :name, length: { maximum: 200 }
  validates :every_n_days, numericality: { only_integer: true, in: 1..MAX_EVERY }

  # Blank rows exist briefly while the user is typing a new one.
  scope :usable, -> { where.not(name: "") }

  before_validation :start_today, on: :create
  before_create :place_last
  # A new rhythm starts counting from today.
  before_update -> { self.starts_on = user.today }, if: :every_n_days_changed?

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

  def start_today
    self.starts_on ||= user&.today
  end

  def place_last
    return if position.to_i.positive? || user.nil?

    self.position = (user.renewals.maximum(:position) || -1) + 1
  end
end
