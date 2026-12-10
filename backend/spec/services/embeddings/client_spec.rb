require "rails_helper"

RSpec.describe Embeddings::Client do
  subject(:client) { described_class.new(base_url: "http://embedder.test") }

  let(:json_headers) { { "Content-Type" => "application/json" } }

  describe "#embed" do
    it "posts the texts and kind, and returns the vectors" do
      stub_request(:post, "http://embedder.test/embed")
        .with(body: { texts: [ "hello" ], kind: "query" })
        .to_return(headers: json_headers, body: { model: "bge", dim: 2, vectors: [ [ 0.1, 0.2 ] ] }.to_json)

      expect(client.embed([ "hello" ], kind: "query")).to eq([ [ 0.1, 0.2 ] ])
    end

    it "sends passages by default" do
      stub = stub_request(:post, "http://embedder.test/embed")
        .with(body: { texts: [ "hello" ], kind: "passage" })
        .to_return(headers: json_headers, body: { vectors: [ [ 0.1 ] ] }.to_json)

      client.embed([ "hello" ])

      expect(stub).to have_been_requested
    end

    it "raises when the embedder rejects the request" do
      stub_request(:post, "http://embedder.test/embed").to_return(status: 422)

      expect { client.embed([ "hello" ]) }.to raise_error(Faraday::UnprocessableEntityError)
    end
  end

  describe "#healthy?" do
    it "is true when the embedder answers /health" do
      stub_request(:get, "http://embedder.test/health").to_return(headers: json_headers, body: "{}")

      expect(client).to be_healthy
    end

    it "is false when the embedder can't be reached" do
      stub_request(:get, "http://embedder.test/health").to_raise(Faraday::ConnectionFailed)

      expect(client).not_to be_healthy
    end
  end
end
