require "rails_helper"

RSpec.describe Llm do
  describe ".provider" do
    it "is mock when the Groq key is blank" do
      expect(described_class.provider(api_key: "")).to eq("mock")
      expect(described_class.provider(api_key: nil)).to eq("mock")
    end

    it "is groq when a key is set" do
      expect(described_class.provider(api_key: "gsk_test")).to eq("groq")
    end
  end

  describe ".client" do
    it "is the mock when the Groq key is blank" do
      expect(described_class.client(api_key: "")).to be_a(Llm::MockClient)
    end

    it "is the Groq client when a key is set" do
      expect(described_class.client(api_key: "gsk_test")).to be_a(Llm::GroqClient)
    end
  end
end
