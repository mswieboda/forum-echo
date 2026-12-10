require "rails_helper"

# Recorded fixtures: topic 9605 (6 posts, all on 2026-12-08) and topic 5168 (first post from 2022,
# one reply on 2026-12-08). The next page starts with a topic bumped on 2026-11-23, which ends the window.
RSpec.describe Ingestion::IngestWindow do
  subject(:ingest) do
    described_class.new(client: discourse_client, window_start: window_start, max_topics: 100, max_posts: 50,
                        rechunker: Chunking::TopicRechunker.new(embeddings: embeddings),
                        projector: Projection::PcaProjector.new(window_start: window_start))
  end

  let(:window_start) { Time.zone.parse("2026-12-02T00:00:00Z") }
  let(:embeddings) { FakeEmbeddings.new }

  before do
    stub_discourse("/categories.json", "categories", query: { include_subcategories: "true" })
    stub_latest_page(0, "latest_page_0")
    stub_latest_page(1, "latest_page_1")
    stub_discourse("/t/9605.json", "topic_9605")
    stub_discourse("/t/5168.json", "topic_5168")
    stub_discourse_posts(5168, "topic_5168_posts")
  end

  it "stores the window's topics and posts and returns the counts" do
    expect(ingest.call).to eq(topics_seen: 2, posts_upserted: 8, chunks_embedded: 2) # each topic fits in one chunk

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

  it "is idempotent: a second run writes nothing, embeds nothing and duplicates nothing" do
    ingest.call
    chunk_count = Chunk.count

    expect(ingest.call).to eq(topics_seen: 2, posts_upserted: 0, chunks_embedded: 0)
    expect([ Topic.count, Post.count, Chunk.count ]).to eq([ 2, 8, chunk_count ])
  end

  it "chunks each topic's selected posts, old first post included, and maps every chunk" do
    ingest.call

    expect(Chunk.where(topic_id: 5168).pluck(:post_numbers).flatten).to eq([ 1, 51 ])
    expect(Chunk.where(topic_id: 9605).pluck(:post_numbers).flatten).to eq([ 1, 2, 3, 4, 5, 6 ])
    expect(Chunk.in_window(window_start).count).to eq(Chunk.count)
    expect(Chunk.pluck(:x, :y).flatten).to all(be_between(-1.0, 1.0))
  end

  it "chunks only this run's posts, not older ones already stored for the topic" do
    ingest.call
    Topic.find(5168).posts.create!(id: 1, post_number: 2, author: "old", posted_at: Time.zone.parse("2023-01-01"),
                                   body_text: "a reply that has left the window", content_hash: "old")

    ingest.call

    expect(Chunk.where(topic_id: 5168).pluck(:post_numbers).flatten).to eq([ 1, 51 ])
  end

  it "updates a post whose content changed" do
    ingest.call
    Post.find(36411).update!(body_text: "old text", content_hash: "old hash")

    expect(ingest.call).to include(posts_upserted: 1, chunks_embedded: 0)
    expect(Post.find(36411).body_text).to start_with("Hi everyone!")
  end
end
