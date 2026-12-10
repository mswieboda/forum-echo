require "rails_helper"

RSpec.describe IngestRun do
  it "starts queued with zero counts" do
    expect(described_class.create!).to have_attributes(status: "queued", topics_seen: 0, posts_upserted: 0,
                                                       chunks_embedded: 0)
  end

  it "rejects an unknown status" do
    expect(described_class.new(status: "paused")).not_to be_valid
  end
end
