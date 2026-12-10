require "rails_helper"

RSpec.describe Post do
  it "requires a topic, its Discourse fields and a content_hash" do
    post = described_class.new

    expect(post).not_to be_valid
    expect(post.errors.attribute_names)
      .to include(:topic, :post_number, :author, :posted_at, :body_text, :content_hash)
  end
end
