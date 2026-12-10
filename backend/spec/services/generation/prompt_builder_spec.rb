require "rails_helper"

RSpec.describe Generation::PromptBuilder do
  subject(:builder) { described_class.new }

  let(:report) { Report.new(window_from: Time.zone.parse("2026-12-02 10:00"), window_to: Time.zone.parse("2026-12-09 10:00")) }
  let(:topic) { Topic.new(title: "I'm archiving the GTK bindings", url: "https://forum.test/t/gtk/9601") }
  let(:chunk) { Chunk.new(topic: topic, header: "[Topic: I'm archiving the GTK bindings]", body_text: "Post #1 by jhass: hello") }
  let(:context) { Retrieval::RetrievedContext.new(chunks: [ chunk ]) }

  let(:prompt_a) { builder.call(report) }
  let(:prompt_b) { builder.call(report, context: context) }

  it "gives B the retrieved chunks with their source and the instruction to cite" do
    expect(prompt_b[:user]).to include("Source: [I'm archiving the GTK bindings](https://forum.test/t/gtk/9601)",
                                       chunk.text, "Cite the threads")
  end

  it "gives A no forum context, only general knowledge" do
    expect(prompt_a[:user]).to include("Use your general knowledge")
    expect(prompt_a[:user]).not_to include("Source:", "GTK", "Cite the threads")
  end

  it "shares the system prompt and the template between A and B" do
    expect(prompt_a[:system]).to eq(prompt_b[:system])

    template = "# Crystal Community Voices: 2026-12-02 – 2026-12-09"
    shared_part = prompt_a[:user].split("You can't see").first
    expect(shared_part).to include(template)
    expect(prompt_b[:user]).to start_with(shared_part)
  end
end
