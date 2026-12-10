require "rails_helper"

RSpec.describe RetrievalEvent do
  it "requires a chunk, report, query and rank" do
    event = described_class.new

    expect(event).not_to be_valid
    expect(event.errors.attribute_names).to include(:chunk, :report, :query, :rank)
  end

  it "allows a missing distance, for coverage-guard picks" do
    expect(described_class.new(query: "coverage", rank: 1).tap(&:validate).errors[:distance]).to be_empty
  end
end
