require "rails_helper"

RSpec.describe Llm::GroqClient do
  subject(:client) { described_class.new(api_key: "gsk_test", model: "openai/gpt-oss-120b", max_completion_tokens: 1500) }

  let(:url) { "https://api.groq.com/openai/v1/chat/completions" }

  def stub_completion(content:, finish_reason: "stop")
    stub_request(:post, url).to_return(
      headers: { "Content-Type" => "application/json" },
      body: { choices: [ { message: { content: content }, finish_reason: finish_reason } ],
              usage: { prompt_tokens: 800, completion_tokens: 600, total_tokens: 1400 } }.to_json
    )
  end

  it "sends the chat request with the shared settings and returns the answer" do
    stub_completion(content: "# Crystal Community Voices")

    expect(client.complete(system: "You are the editor", user: "Write the digest")).to eq("# Crystal Community Voices")
    expect(a_request(:post, url).with(
      headers: { "Authorization" => "Bearer gsk_test" },
      body: {
        model: "openai/gpt-oss-120b",
        messages: [ { role: "system", content: "You are the editor" }, { role: "user", content: "Write the digest" } ],
        temperature: 0.3, max_completion_tokens: 1500, reasoning_effort: "low"
      }
    )).to have_been_made
  end

  it "raises when the model spent its tokens without answering" do
    stub_completion(content: "", finish_reason: "length")

    expect { client.complete(system: "s", user: "u") }.to raise_error(RuntimeError, /no answer \(finish_reason: length\)/)
  end

  describe "on 429" do
    it "raises RateLimitedError with Groq's retry-after in seconds" do
      stub_request(:post, url).to_return(status: 429, headers: { "retry-after" => "7" })

      expect { client.complete(system: "s", user: "u") }
        .to raise_error(Llm::RateLimitedError, "Groq free-tier limit hit, try again in 7 s") { |error| expect(error.retry_after).to eq(7) }
    end

    it "leaves retry_after empty when Groq doesn't send one" do
      stub_request(:post, url).to_return(status: 429)

      expect { client.complete(system: "s", user: "u") }
        .to raise_error(Llm::RateLimitedError) { |error| expect(error.retry_after).to be_nil }
    end
  end
end
