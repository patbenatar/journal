# Paused for a few days (Settings): until `paused_until`, the first day it's
# back, today's page leaves it out unless it was already answered or done.
# Only what's shown changes; it's still laid out on pages, and ChatGPT still
# sees it.
module Pausable
  extend ActiveSupport::Concern

  MAX_PAUSE_DAYS = 60

  included do
    validate :pause_is_not_too_long, if: :will_save_change_to_paused_until?
  end

  def paused_on?(date)
    paused_until.present? && date < paused_until
  end

  private

  # (A day already gone just means it isn't paused: a change made offline
  # can arrive after its pause would have ended.)
  def pause_is_not_too_long
    return if paused_until.nil? || paused_until <= user.today + MAX_PAUSE_DAYS

    errors.add(:paused_until, "can be at most #{MAX_PAUSE_DAYS} days from now")
  end
end
