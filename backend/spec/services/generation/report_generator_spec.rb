require "rails_helper"

RSpec.describe Generation::ReportGenerator do
  subject(:generator) { described_class.new(llm: llm, retriever: retriever) }

  # Records each prompt and answers "A" first, then "B"; raises on B when asked to.
  let(:llm_class) do
    Class.new do
      attr_reader :prompts

      def initialize(fail_on_b: false)
        @prompts = []
        @fail_on_b = fail_on_b
      end

      def provider
        "fake"
      end

      def model
        "fake-model"
      end

      def complete(system:, user:)
        @prompts << { system: system, user: user }
        raise Llm::RateLimitedError.new(retry_after: 5) if @fail_on_b && @prompts.size == 2

        @prompts.size == 1 ? "A markdown" : "B markdown"
      end
    end
  end
  let(:llm) { llm_class.new }
  let(:retriever) { instance_double(Retrieval::Retriever, call: Retrieval::RetrievedContext.new(chunks: [ chunk ])) }
  let(:topic) { Topic.create!(id: 1, title: "GTK bindings", slug: "gtk", url: "https://forum.test/t/1") }
  let(:chunk) do
    topic.chunks.create!(header: "[Topic: GTK bindings]", body_text: "archived", token_estimate: 10, content_hash: "h",
                         embedding: Array.new(384, 0.1), first_posted_at: 1.day.ago, last_posted_at: 1.day.ago)
  end
  let(:report) { Report.create!(window_from: 7.days.ago, window_to: Time.current) }

  before { chunk }

  it "runs A without context, then B with the retrieved context, and saves both" do
    generator.call(report)

    expect(report.reload).to have_attributes(llm_provider: "fake", model: "fake-model",
                                             no_rag_markdown: "A markdown", rag_markdown: "B markdown")
    prompt_a, prompt_b = llm.prompts
    expect(prompt_a[:system]).to eq(prompt_b[:system])
    expect(prompt_a[:user]).not_to include("Source:")
    expect(prompt_b[:user]).to include("Source: [GTK bindings](https://forum.test/t/1)")
  end

  it "keeps A when B fails" do
    failing = described_class.new(llm: llm_class.new(fail_on_b: true), retriever: retriever)

    expect { failing.call(report) }.to raise_error(Llm::RateLimitedError)
    expect(report.reload).to have_attributes(no_rag_markdown: "A markdown", rag_markdown: nil)
  end

  it "fails before calling the LLM when the window has no chunks" do
    chunk.update!(last_posted_at: 30.days.ago)

    expect { generator.call(report) }.to raise_error(RuntimeError, /run forum:ingest first/)
    expect(llm.prompts).to be_empty
  end
end
