require "rails_helper"

RSpec.describe Chunk do
  let(:topic) { Topic.create!(id: 1, title: "Crystal 1.15", slug: "crystal-1-15", url: "https://forum.test/t/crystal-1-15/1") }

  # A unit vector along one of the 384 axes, optionally tilted toward a second axis.
  def vector(axis, tilt_axis: nil, tilt: 0.0)
    Array.new(384, 0.0).tap do |values|
      values[axis] = 1.0
      values[tilt_axis] = tilt if tilt_axis
    end
  end

  def create_chunk(name, embedding: vector(0), last_posted_at: 1.day.ago)
    topic.chunks.create!(header: "[Topic: #{name}]", body_text: name, token_estimate: 10, content_hash: name,
                         embedding: embedding, first_posted_at: last_posted_at, last_posted_at: last_posted_at)
  end

  it "requires its text, hash, embedding and dates" do
    chunk = described_class.new(topic: topic)

    expect(chunk).not_to be_valid
    expect(chunk.errors.attribute_names).to include(:header, :body_text, :content_hash, :embedding, :last_posted_at)
  end

  it "rejects a duplicate content_hash" do
    create_chunk("same")

    duplicate = topic.chunks.new(content_hash: "same")

    expect(duplicate).not_to be_valid
    expect(duplicate.errors[:content_hash]).to include("has already been taken")
  end

  describe ".in_window" do
    it "returns chunks whose newest post is inside the window" do
      recent = create_chunk("recent", last_posted_at: 2.days.ago)
      create_chunk("old", last_posted_at: 30.days.ago)

      expect(described_class.in_window).to eq([ recent ])
      expect(described_class.in_window(31.days.ago).count).to eq(2)
    end
  end

  describe ".most_retrieved" do
    it "returns retrieved chunks only, most retrieved first, ties by id" do
      create_chunk("never")
      twice = create_chunk("twice").tap { |chunk| chunk.update!(retrieval_count: 2) }
      five = create_chunk("five").tap { |chunk| chunk.update!(retrieval_count: 5) }
      also_twice = create_chunk("also twice").tap { |chunk| chunk.update!(retrieval_count: 2) }

      expect(described_class.most_retrieved).to eq([ five, twice, also_twice ])
    end
  end

  describe "#snippet" do
    it "flattens whitespace and cuts long text" do
      chunk = described_class.new(body_text: "Post #1 by ann:\n#{"word " * 50}")

      expect(chunk.snippet).to start_with("Post #1 by ann: word word")
      expect(chunk.snippet.length).to eq(160)
      expect(chunk.snippet).to end_with("...")
    end
  end

  it "finds nearest neighbours by cosine distance" do
    create_chunk("far", embedding: vector(1))
    create_chunk("near", embedding: vector(0, tilt_axis: 1, tilt: 0.1))
    create_chunk("same direction", embedding: vector(0).map { |value| value * 5 })

    neighbours = described_class.nearest_neighbors(:embedding, vector(0), distance: "cosine").first(3)

    expect(neighbours.map(&:body_text)).to eq([ "same direction", "near", "far" ])
    expect(neighbours.first.neighbor_distance).to be_within(1e-6).of(0.0)
  end
end
