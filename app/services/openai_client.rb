require "net/http"

# Minimal client for OpenAI's Responses API with Structured Outputs. A plain
# HTTP hop (rather than an SDK) keeps it small and trivially stubbable in tests.
class OpenaiClient
  ENDPOINT = URI("https://api.openai.com/v1/responses")
  DEFAULT_MODEL = "gpt-6.2-sol".freeze

  class Error < StandardError; end
  class NotConfigured < Error; end

  def self.configured?
    api_key.present?
  end

  def self.api_key
    ENV["OPENAI_API_KEY"].presence
  end

  def self.model
    ENV["OPENAI_MODEL"].presence || DEFAULT_MODEL
  end

  # Returns the parsed JSON object the model produced for `schema`.
  def structured(instructions:, input:, schema:, name:)
    raise NotConfigured, "OPENAI_API_KEY is not set" unless self.class.configured?

    body = {
      model: self.class.model,
      instructions: instructions,
      input: input,
      text: { format: { type: "json_schema", name: name, schema: schema, strict: true } }
    }
    JSON.parse(output_text(post(body)))
  rescue JSON::ParserError => e
    raise Error, "Unparseable model output: #{e.message}"
  end

  private

  def post(body)
    request = Net::HTTP::Post.new(ENDPOINT)
    request["Authorization"] = "Bearer #{self.class.api_key}"
    request["Content-Type"] = "application/json"
    request.body = body.to_json

    response = Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 10, read_timeout: 90) do |http|
      http.request(request)
    end
    raise Error, "OpenAI #{response.code}: #{response.body.to_s.truncate(500)}" unless response.is_a?(Net::HTTPSuccess)

    JSON.parse(response.body)
  rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET => e
    raise Error, "OpenAI request failed: #{e.class}: #{e.message}"
  end

  def output_text(data)
    text = data["output_text"].presence ||
      Array(data["output"]).flat_map { |item| Array(item["content"]) }
                           .find { |part| part["type"] == "output_text" }&.dig("text")
    raise Error, "OpenAI response had no output text" if text.blank?

    text
  end
end
