module Renewals
  # Picks the idea that comes with a renewal on a day's page, at random but
  # like drawing from a bag: none comes back until all the others have had
  # their turn (counted over the pages before `date`), and a new bag never
  # starts with the one just given.
  module Inspiration
    module_function

    HISTORY = 500

    def pick(renewal, date:, random: Random)
      ideas = renewal.ideas
      return "" if ideas.empty?

      history = given_before(renewal, date, ideas)
      drawn = []
      history.each do |given|
        drawn << given unless drawn.include?(given)
        drawn = [] if drawn.size == ideas.size
      end
      left = ideas - drawn
      left -= [ history.last ] if drawn.empty? && ideas.size > 1
      left[random.rand(left.size)]
    end

    # The ideas given on earlier pages, oldest first (only ones still listed).
    def given_before(renewal, date, ideas)
      EntryRenewal.joins(:entry)
        .where(renewal: renewal).where(entries: { date: ...date })
        .order("entries.date DESC").limit(HISTORY)
        .pluck(:inspiration)
        .reverse
        .select { |given| ideas.include?(given) }
    end
  end
end
