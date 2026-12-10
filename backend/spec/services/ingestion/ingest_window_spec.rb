require "rails_helper"

# Recorded fixtures: topic 9605 (6 posts, all on 2026-12-08) and topic 5168 (first post from 2022,
# one reply on 2026-12-08). The next page starts with a topic bumped on 2026-11-23, which ends the window.
RSpec.describe Ingestion::IngestWindow do
  subject(:ingest) do
    described_class.new(client: discourse_client, window_start: Time.zone.parse("2026-12-02T00:00:00Z"),
                        max_topics: 100, max_posts: 50)
  end

  before do
    stub_discourse("/categories.json", "categories", query: { include_subcategories: "true" })
    stub_latest_page(0, "latest_page_0")
    stub_latest_page(1, "latest_page_1")
    stub_discourse("/t/9605.json", "topic_9605")
    stub_discourse("/t/5168.json", "topic_5168")
    stub_discourse_posts(5168, "topic_5168_posts")
  end

  it "stores the window's topics and posts and returns the counts" do
    expect(ingest.call).to eq(topics_seen: 2, posts_upserted: 8)

    topic = Topic.find(9605)
    expect(topic).to have_attributes(
      title: "Creating a UInt8 or other kind-specific int via macro", category: "Help & Support", posts_count: 6,
      url: "#{DiscourseStubs::BASE_URL}/t/creating-a-uint8-or-other-kind-specific-int-via-macro/9605"
    )
    expect(topic.posts.order(:post_number).pluck(:post_number)).to eq([ 1, 2, 3, 4, 5, 6 ])
  end

  it "keeps an old topic's first post as context for its recent reply" do
    ingest.call

    expect(Topic.find(5168).posts.order(:post_number).pluck(:post_number, :context_only))
      .to eq([ [ 1, true ], [ 51, false ] ])
  end

  it "is idempotent: a second run writes nothing and duplicates nothing" do
    ingest.call

    expect(ingest.call).to eq(topics_seen: 2, posts_upserted: 0)
    expect([ Topic.count, Post.count ]).to eq([ 2, 8 ])
  end

  it "updates a post whose content changed" do
    ingest.call
    Post.find(36411).update!(body_text: "old text", content_hash: "old hash")

    expect(ingest.call[:posts_upserted]).to eq(1)
    expect(Post.find(36411).body_text).to start_with("Hi everyone!")
  end
end
