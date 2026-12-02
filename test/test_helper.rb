ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require_relative "support/openai_stub"

# No test may reach the network (OpenAI is stubbed at the HTTP hop).
WebMock.disable_net_connect!(allow_localhost: true)

module ActiveSupport
  class TestCase
    parallelize(workers: :number_of_processors)

    PASSWORD = "password123".freeze

    def create_user(email: "user-#{SecureRandom.hex(4)}@example.com", **attrs)
      User.create!(email: email, password: PASSWORD, **attrs)
    end
  end
end
