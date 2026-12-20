class User < ApplicationRecord
  devise :database_authenticatable, :registerable, :recoverable, :rememberable, :validatable

  has_many :prompt_templates, -> { order(:position, :id) }, dependent: :delete_all, inverse_of: :user
  has_many :entries, dependent: :destroy
  has_many :renewals, -> { order(:position, :id) }, dependent: :delete_all, inverse_of: :user
  has_many :oauth_tokens, dependent: :delete_all
  has_many :api_tokens, dependent: :delete_all
  has_many :api_idempotency_keys, dependent: :delete_all
  has_many :oauth_authorization_codes, dependent: :delete_all

  FRESH_QUESTION_SOURCES = %w[app chatgpt].freeze
  # When ChatGPT writes the fresh questions, the page waits for it until this
  # local hour; after that the app writes any that haven't arrived.
  CHATGPT_DEADLINE_HOUR = 10

  validates :time_zone, presence: true
  validate :time_zone_must_exist
  validates :personal_context, length: { maximum: 20_000 }
  validates :fresh_question_source, inclusion: { in: FRESH_QUESTION_SOURCES }

  after_create :seed_default_prompt_templates

  DEFAULT_FIXED_PROMPTS = [
    "What am I grateful for today?",
    "How am I feeling right now, and where do I notice it in my body?"
  ].freeze
  DEFAULT_RANDOM_INSTRUCTIONS = [
    "A gentle, specific reflective question that helps me look at something I'm working through right now from a new angle."
  ].freeze

  def zone
    ActiveSupport::TimeZone[time_zone] || ActiveSupport::TimeZone["UTC"]
  end

  # The user's current calendar day, which decides which page is "today".
  def today
    Time.current.in_time_zone(zone).to_date
  end

  def local_now
    Time.current.in_time_zone(zone)
  end

  def chatgpt_writes_questions?
    fresh_question_source == "chatgpt"
  end

  # Should a page for `date` leave its fresh questions for ChatGPT to write?
  def wait_for_chatgpt?(date)
    chatgpt_writes_questions? && date == today && local_now.hour < CHATGPT_DEADLINE_HOUR
  end

  private

  def time_zone_must_exist
    return if time_zone.blank?

    TZInfo::Timezone.get(time_zone)
  rescue TZInfo::InvalidTimezoneIdentifier
    errors.add(:time_zone, "is not a recognized time zone")
  end

  # A new account starts with a small, editable example setup so the very first
  # page isn't empty.
  def seed_default_prompt_templates
    DEFAULT_FIXED_PROMPTS.each_with_index do |body, i|
      prompt_templates.create!(kind: "fixed", body: body, position: i)
    end
    DEFAULT_RANDOM_INSTRUCTIONS.each_with_index do |body, i|
      prompt_templates.create!(kind: "random", body: body, position: i)
    end
  end
end
