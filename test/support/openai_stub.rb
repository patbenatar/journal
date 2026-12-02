# Helpers for scripting OpenAI Responses API replies in tests.
module OpenaiStub
  def with_openai_key(key = "test-key")
    previous = ENV["OPENAI_API_KEY"]
    ENV["OPENAI_API_KEY"] = key
    yield
  ensure
    ENV["OPENAI_API_KEY"] = previous
  end

  # Replies with one prompt per pending slot ("Prompt for slot <id>") unless
  # `prompts` is given. Returns the WebMock stub so callers can assert on it.
  def stub_openai_prompts(prompts = nil, &block)
    stub_request(:post, OpenaiClient::ENDPOINT.to_s).to_return do |request|
      body = JSON.parse(request.body)
      ids = body["input"].scan(/^Slot (\d+):/).flatten.map(&:to_i)
      block&.call(body)
      payload = { prompts: prompts || ids.map { |id| { id: id, prompt: "Prompt for slot #{id}" } } }
      {
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: { output: [ { type: "message", content: [ { type: "output_text", text: payload.to_json } ] } ] }.to_json
      }
    end
  end
end

ActiveSupport::TestCase.include(OpenaiStub)
