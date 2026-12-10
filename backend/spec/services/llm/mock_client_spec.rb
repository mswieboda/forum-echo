require "rails_helper"

RSpec.describe Llm::MockClient do
  subject(:client) { described_class.new }

  it "answers in the report layout, labeled MOCK" do
    answer = client.complete(system: "s", user: "no context here")

    expect(answer).to include("(MOCK)", "## The week in one line", "## What we expect next week")
    expect(answer).to include("- none: this prompt had no forum context")
  end

  it "lists the topics of the prompt's Source lines, once each" do
    user = "Source: [GTK bindings](https://forum.test/t/1)\n...\nSource: [GTK bindings](https://forum.test/t/1)\n" \
           "Source: [Crystal 1.15](https://forum.test/t/2)\n"

    expect(client.complete(system: "s", user: user)).to include("- GTK bindings\n- Crystal 1.15\n")
  end
end
