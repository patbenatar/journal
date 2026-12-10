module Renewals
  # Decides which days a renewal is due. Every-day renewals are always due.
  # One that comes "now and then" (every N days) is due once in each N-day
  # window counted from its `starts_on`, on a day picked at random but fixed
  # (a hash of the renewal and the window), and never sooner than half a
  # window after the last one, so two don't land back to back.
  module Schedule
    module_function

    def due_on?(renewal, date)
      return true if renewal.every_day?
      return false if date < renewal.starts_on

      n = renewal.every_n_days
      window = (date - renewal.starts_on).to_i / n
      pick_in(renewal, window) == date
    end

    # The day picked in window `window` (0-based).
    def pick_in(renewal, window)
      n = renewal.every_n_days
      gap = (n / 2.0).ceil
      previous = nil
      (0..window).each do |w|
        start = renewal.starts_on + (w * n)
        lo = previous ? [ start, previous + gap ].max : start
        hi = start + n - 1
        span = (hi - lo).to_i + 1
        previous = lo + (seed(renewal, w) % span)
      end
      previous
    end

    def seed(renewal, window)
      Digest::SHA256.hexdigest("#{renewal.id}:#{renewal.starts_on.iso8601}:#{window}")[0, 8].to_i(16)
    end
  end
end
