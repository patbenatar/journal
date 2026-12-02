# Development seed: a demo account (demo@example.com / password123) with a few
# past pages so History has something to show.
return unless Rails.env.development?

user = User.find_or_create_by!(email: "demo@example.com") do |u|
  u.password = "password123"
  u.personal_context = "Working on setting boundaries at work; sleeping poorly; training for a half marathon."
end

[ 3, 2, 1 ].each do |days_ago|
  date = user.today - days_ago
  next if user.entries.exists?(date: date)

  entry = Entries::Open.call(user: user, date: date)
  entry.entry_prompts.first&.update!(response: "Coffee on the porch before anyone else was up. (#{days_ago} days ago)")
  entry.update!(notes: "Long day, but a good run in the evening.")
end
