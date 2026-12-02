# A prompt on one day's page and the user's response to it. See the migration
# for the kind / status / source vocabularies.
class EntryPrompt < ApplicationRecord
  belongs_to :entry, touch: true
  belongs_to :prompt_template, optional: true

  enum :kind, %w[fixed random custom].index_by(&:itself), validate: true
  enum :status, %w[ready pending failed].index_by(&:itself), validate: true
  enum :source, %w[template openai fallback user chatgpt].index_by(&:itself), validate: true, prefix: :from

  validates :body, length: { maximum: 2_000 }
  validates :response, length: { maximum: 100_000 }

  before_create :place_last

  def answered?
    response.strip.present?
  end

  private

  def place_last
    return if position.to_i.positive? || entry.nil?

    self.position = (entry.entry_prompts.maximum(:position) || 0) + 1
  end
end
