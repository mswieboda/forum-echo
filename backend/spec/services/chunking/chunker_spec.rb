require "rails_helper"

RSpec.describe Chunking::Chunker do
  subject(:chunker) { described_class.new }

  let(:topic) do
    Topic.new(id: 7, title: "Crystal 1.15 released", category: "News", tags: [ "release", "compiler" ],
              slug: "crystal-1-15-released", url: "https://forum.test/t/crystal-1-15-released/7")
  end

  # body_tokens is the size of the body alone; the "Post #n by author:" label adds about 6 tokens.
  def post(number, body_tokens: 50, body: nil, posted_at: Time.zone.parse("2026-12-0#{[ number, 9 ].min}T10:00:00Z"))
    Post.new(topic_id: topic.id, post_number: number, author: "user#{number}", posted_at: posted_at,
             body_text: body || "word " * (body_tokens * 4 / 5))
  end

  describe "chunk boundaries" do
    it "packs consecutive small posts into one chunk" do
      chunks = chunker.call(topic, [ post(1), post(2), post(3) ])

      expect(chunks.map(&:post_numbers)).to eq([ [ 1, 2, 3 ] ])
      expect(chunks.first.body_text).to start_with("Post #1 by user1:\nword")
      expect(chunks.first.body_text).to include("\n\nPost #2 by user2:\n")
    end

    it "starts a new chunk when the next post would go over the limit" do
      chunks = chunker.call(topic, [ post(1, body_tokens: 150), post(2, body_tokens: 150), post(3, body_tokens: 150) ])

      expect(chunks.map(&:post_numbers)).to eq([ [ 1, 2 ], [ 3 ] ])
    end

    it "packs posts in post_number order, whatever order they arrive in" do
      chunks = chunker.call(topic, [ post(3), post(1), post(2) ])

      expect(chunks.first.post_numbers).to eq([ 1, 2, 3 ])
    end

    it "splits only a post that is over the limit on its own, keeping its label on every piece" do
      # 7 paragraphs of ~128 tokens: split into 3 + 3 + 1 paragraphs, and the small last piece packs with post #3.
      big = post(2, body: Array.new(7) { |i| "paragraph #{i} " + "word " * 100 }.join("\n\n"))

      chunks = chunker.call(topic, [ post(1), big, post(3) ])

      expect(chunks.map(&:post_numbers)).to eq([ [ 1 ], [ 2 ], [ 2 ], [ 2, 3 ] ])
      expect(chunks.drop(1).map(&:body_text)).to all(include("Post #2 by user2:\n"))
      expect(chunks.map { |chunk| Chunking::TokenEstimate.for(chunk.body_text) }).to all(be <= 400)
    end

    it "cuts a single huge paragraph by length" do
      chunks = chunker.call(topic, [ post(1, body: "x" * 4000) ])

      expect(chunks.size).to eq(3)
      expect(chunks.map { |chunk| Chunking::TokenEstimate.for(chunk.body_text) }).to all(be <= 400)
      expect(chunks.sum { |chunk| chunk.body_text.count("x") }).to eq(4000)
    end

    it "packs an old first post (kept as context) with the recent replies" do
      first = post(1, posted_at: Time.zone.parse("2022-12-10T09:00:00Z"))

      chunk = chunker.call(topic, [ first, post(51) ]).sole

      expect(chunk).to have_attributes(post_numbers: [ 1, 51 ], first_posted_at: first.posted_at,
                                       last_posted_at: Time.zone.parse("2026-12-09T10:00:00Z"))
    end
  end

  describe "header" do
    it "labels the chunk with topic, category, tags, post range and date range" do
      chunk = chunker.call(topic, [ post(2), post(4) ]).sole

      expect(chunk.header).to eq("[Topic: Crystal 1.15 released] [Category: News] [Tags: release, compiler] " \
                                 "[Posts #2–#4] [2026-12-02–2026-12-04]")
      expect(chunk.text).to eq("#{chunk.header}\n#{chunk.body_text}")
    end

    it "says none for a missing category or no tags" do
      topic.assign_attributes(category: nil, tags: [])

      expect(chunker.call(topic, [ post(1) ]).sole.header).to include("[Category: none] [Tags: none]")
    end
  end

  describe "content_hash and token_estimate" do
    it "hashes the header and text, and estimates tokens for both" do
      chunk = chunker.call(topic, [ post(1) ]).sole

      expect(chunk.content_hash).to eq(Digest::SHA256.hexdigest(chunk.text))
      expect(chunk.token_estimate).to eq(Chunking::TokenEstimate.for(chunk.text))
    end

    it "is stable: the same posts give the same hashes" do
      posts = [ post(1, body_tokens: 300), post(2, body_tokens: 300) ]

      expect(chunker.call(topic, posts).map(&:content_hash)).to eq(chunker.call(topic, posts).map(&:content_hash))
    end

    it "changes only the last chunk's hash when a reply is added" do
      before = chunker.call(topic, [ post(1, body_tokens: 300), post(2), post(3) ])
      after = chunker.call(topic, [ post(1, body_tokens: 300), post(2), post(3), post(4) ])

      expect(after.first.content_hash).to eq(before.first.content_hash)
      expect(after.last.content_hash).not_to eq(before.last.content_hash)
    end
  end
end
