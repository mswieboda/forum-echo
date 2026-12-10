require "rails_helper"

RSpec.describe Topic do
  it "requires a title, slug and url" do
    topic = described_class.new

    expect(topic).not_to be_valid
    expect(topic.errors.attribute_names).to include(:title, :slug, :url)
  end
end
