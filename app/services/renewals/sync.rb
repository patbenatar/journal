module Renewals
  # Brings a page's renewals in line with the user's setup. A new page gets
  # everything due that day. Today's page keeps following the setup: renewals
  # added or newly due appear, renamed ones take the new name, and ones removed
  # or no longer due leave — unless they were already done, which stay as a
  # record. Past pages are never synced (pages are snapshots).
  class Sync
    def self.call(entry:)
      new(entry).call
    end

    def initialize(entry)
      @entry = entry
    end

    def call
      due = @entry.user.renewals.usable.order(:position, :id).select { |r| r.due_on?(@entry.date) }
      rows = @entry.entry_renewals.to_a
      existing = rows.select(&:renewal_id).index_by(&:renewal_id)
      due_ids = due.map(&:id)

      EntryRenewal.transaction do
        rows.each { |row| row.destroy! unless row.done? || due_ids.include?(row.renewal_id) }
        due.each_with_index do |renewal, i|
          attrs = { name: renewal.name, every_n_days: renewal.every_n_days, position: i }
          if (row = existing[renewal.id])
            row.update!(row.done? ? { position: i } : attrs)
          else
            @entry.entry_renewals.create!(attrs.merge(renewal: renewal))
          end
        end
      end
      @entry.entry_renewals.reset
      @entry
    rescue ActiveRecord::RecordNotUnique
      # Two requests synced the same page at once; the other one won.
      @entry.entry_renewals.reset
      @entry
    end
  end
end
