# A renewal on one day's page (see the migration).
class EntryRenewal < ApplicationRecord
  belongs_to :entry, touch: true
  belongs_to :renewal, optional: true

  def done?
    completed_at.present?
  end
end
