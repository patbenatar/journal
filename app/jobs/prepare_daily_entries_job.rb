# Hourly: lays out today's page for every user whose local day has started
# (after PREPARE_HOUR), so AI prompts are ready before they open the app, and
# lets the app write any fresh questions ChatGPT didn't deliver by its deadline.
class PrepareDailyEntriesJob < ApplicationJob
  queue_as :default

  PREPARE_HOUR = 3

  def perform
    User.find_each do |user|
      local_now = Time.current.in_time_zone(user.zone)
      next if local_now.hour < PREPARE_HOUR

      entry = Entries::Open.call(user: user, date: local_now.to_date)
      Prompts::Fallback.call(entry: entry)
    end
  end
end
