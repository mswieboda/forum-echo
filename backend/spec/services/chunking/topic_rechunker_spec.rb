require "rails_helper"

RSpec.describe Chunking::TopicRechunker do
  subject(:rechunker) { described_class.new(embeddings: embeddings) }

  let(:embeddings) { FakeEmbeddings.new }
  let(:topic) { Topic.create!(id: 7, title: "Crystal 1.15 released", slug: "crystal-1-15", url: "https://forum.test/t/7") }

  # ~300 tokens each, so every post gets a chunk of its own.
  def create_post(number, body: "word " * 240)
    topic.posts.create!(id: number, post_number: number, author: "user#{number}", posted_at: 1.day.ago.change(usec: 0),
                        body_text: body, content_hash: Digest::SHA256.hexdigest(body))
  end

  let!(:posts) { [ create_post(1), create_post(2) ] }

  it "embeds and saves every chunk on the first run" do
    expect(rechunker.call(topic, posts)).to eq(2)

    expect(topic.chunks.order(:id).pluck(:post_numbers)).to eq([ [ 1 ], [ 2 ] ])
    expect(topic.chunks.map(&:embedding)).to all(have_attributes(size: 384))
    expect(embeddings.embedded_texts).to eq(topic.chunks.order(:id).map(&:text))
  end

  it "re-embeds nothing when the posts haven't changed" do
    rechunker.call(topic, posts)
    stored_ids = topic.chunks.ids
    embeddings.embedded_texts.clear

    expect(rechunker.call(topic, posts)).to eq(0)
    expect(embeddings.embedded_texts).to be_empty
    expect(topic.chunks.ids).to match_array(stored_ids)
  end

  it "embeds only the new chunk when a reply is added, keeping the others" do
    rechunker.call(topic, posts)
    kept_ids = topic.chunks.ids

    expect(rechunker.call(topic, posts + [ create_post(3) ])).to eq(1)
    expect(topic.chunks.where(id: kept_ids).count).to eq(2)
    expect(topic.chunks.order(:id).last.post_numbers).to eq([ 3 ])
  end

  it "deletes the topic's chunks whose hash disappeared, with their retrieval events" do
    rechunker.call(topic, posts)
    old_chunk = topic.chunks.find_by!(post_numbers: [ 2 ])
    report = Report.create!(window_from: 7.days.ago, window_to: Time.current)
    old_chunk.retrieval_events.create!(report: report, query: "releases", rank: 1, distance: 0.2)
    posts.last.update!(body_text: "edited " * 200)

    expect(rechunker.call(topic, posts)).to eq(1)
    expect(Chunk.exists?(old_chunk.id)).to be(false)
    expect(RetrievalEvent.count).to eq(0)
    expect(topic.chunks.find_by!(post_numbers: [ 2 ]).body_text).to include("edited")
  end

  it "leaves other topics' chunks alone" do
    other = Topic.create!(id: 8, title: "Other", slug: "other", url: "https://forum.test/t/8")
    described_class.new(embeddings: embeddings).call(other, [ other.posts.create!(
      id: 99, post_number: 1, author: "x", posted_at: 1.day.ago, body_text: "another topic", content_hash: "h"
    ) ])

    rechunker.call(topic, posts)

    expect(other.chunks.count).to eq(1)
  end
end
