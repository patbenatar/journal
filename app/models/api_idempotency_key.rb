# The response to a POST sent with an `Idempotency-Key` header, so the same
# request sent again (a retry that never heard back) gets that response
# instead of doing the work twice. Kept a week (`prune`, daily).
class ApiIdempotencyKey < ApplicationRecord
  RETENTION = 7.days
  MAX_KEY_LENGTH = 100

  belongs_to :user

  def self.prune
    where(created_at: ...RETENTION.ago).in_batches.delete_all
  end
end
