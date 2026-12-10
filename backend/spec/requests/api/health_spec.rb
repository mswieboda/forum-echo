require "rails_helper"

RSpec.describe "GET /api/health", type: :request do
  let(:embedder_health) { %r{/health\z} }

  it "reports the database, the embedder and the LLM provider" do
    stub_request(:get, embedder_health).to_return(body: "{}")

    get "/api/health"

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include("db" => true, "embedder" => true)
    expect(response.parsed_body["llm_provider"]).to be_in(%w[groq mock])
  end

  it "reports the embedder as down when it can't be reached" do
    stub_request(:get, embedder_health).to_raise(Faraday::ConnectionFailed)

    get "/api/health"

    expect(response.parsed_body["embedder"]).to be(false)
  end
end
