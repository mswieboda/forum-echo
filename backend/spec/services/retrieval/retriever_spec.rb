require "rails_helper"

RSpec.describe Retrieval::Retriever do
  subject(:retriever) { described_class.new(embeddings: embeddings, queries: %w[releases bugs], token_budget: budget) }

  let(:embeddings) { FakeEmbeddings.new(vectors: { "releases" => axis(0), "bugs" => axis(1) }) }
  let(:budget) { 1_000 }
  let(:report) { Report.create!(window_from: 7.days.ago, window_to: Time.current) }
  let(:busy) { create_topic(1, "Busy thread") }
  let(:quiet) { create_topic(2, "Quiet thread") }

  # A unit vector along one axis, tilted toward a second one: the bigger the tilt, the farther from the first axis.
  def axis(index, tilt_axis: 2, tilt: 0.0)
    Array.new(384, 0.0).tap do |values|
      values[index] = 1.0
      values[tilt_axis] = tilt
    end
  end

  def create_topic(id, title)
    Topic.create!(id: id, title: title, slug: title.parameterize, url: "https://forum.test/t/#{id}", bumped_at: 1.hour.ago)
  end

  def create_chunk(topic, name, embedding:, tokens: 100, last_posted_at: 1.day.ago)
    topic.chunks.create!(header: "[Topic: #{topic.title}]", body_text: name, token_estimate: tokens, content_hash: name,
                         embedding: embedding, first_posted_at: last_posted_at, last_posted_at: last_posted_at)
  end

  def add_posts(topic, count)
    count.times do |index|
      topic.posts.create!(id: topic.id * 100 + index, post_number: index + 1, author: "user", posted_at: 1.day.ago,
                          body_text: "post", content_hash: "#{topic.id}-#{index}")
    end
  end

  # Each query's single nearest chunk (with NEIGHBOURS_PER_QUERY stubbed to 1), so no other chunk is a hit.
  def near_both_queries
    axis(0, tilt_axis: 1, tilt: 1.0)
  end

  def selected_names(context)
    context.chunks.map(&:body_text)
  end

  it "keeps one hit per chunk, with the query that found it closest" do
    both = create_chunk(quiet, "both", embedding: axis(0, tilt_axis: 1, tilt: 0.5))

    retriever.call(report)

    expect(report.retrieval_events.where(chunk: both).pluck(:query)).to eq([ "releases" ])
    expect(report.retrieval_events.find_by(chunk: both).distance).to be < 0.2
  end

  it "orders by distance and never returns chunks outside the window" do
    create_chunk(quiet, "far", embedding: axis(0, tilt: 2.0))
    create_chunk(quiet, "near", embedding: axis(0, tilt: 0.1))
    create_chunk(quiet, "old", embedding: axis(0), last_posted_at: 30.days.ago)

    expect(selected_names(retriever.call(report))).to eq(%w[near far])
  end

  context "with a token budget of 150" do
    let(:budget) { 150 }

    it "skips a chunk that doesn't fit and keeps filling with smaller ones" do
      create_chunk(quiet, "first", embedding: axis(0, tilt: 0.1), tokens: 100)
      create_chunk(quiet, "too big", embedding: axis(0, tilt: 0.2), tokens: 100)
      create_chunk(quiet, "small", embedding: axis(0, tilt: 0.3), tokens: 40)

      context = retriever.call(report)

      expect(selected_names(context)).to eq([ "first", "small" ])
      expect(context.token_estimate).to eq(140)
    end

    it "counts the coverage guard's chunk toward the budget" do
      stub_const("#{described_class}::NEIGHBOURS_PER_QUERY", 1)
      add_posts(busy, 3)
      create_chunk(busy, "busy latest", embedding: axis(5), tokens: 100)
      create_chunk(quiet, "near", embedding: near_both_queries, tokens: 100)

      expect(selected_names(retriever.call(report))).to eq([ "busy latest" ])
    end
  end

  describe "coverage guard" do
    before { stub_const("#{described_class}::NEIGHBOURS_PER_QUERY", 1) }

    it "puts in the latest chunk of an active topic that no query found" do
      add_posts(busy, 3)
      create_chunk(busy, "busy older", embedding: axis(5), last_posted_at: 3.days.ago)
      create_chunk(busy, "busy latest", embedding: axis(6), last_posted_at: 1.day.ago)
      create_chunk(quiet, "near", embedding: near_both_queries)

      expect(selected_names(retriever.call(report))).to eq([ "busy latest", "near" ])
      expect(report.retrieval_events.order(:rank).first).to have_attributes(query: "coverage", distance: nil, rank: 1)
    end

    it "puts an active topic's own hit first, without a duplicate coverage pick" do
      add_posts(busy, 3)
      create_chunk(quiet, "near", embedding: axis(0))
      create_chunk(busy, "busy hit", embedding: axis(1))

      expect(selected_names(retriever.call(report))).to eq([ "busy hit", "near" ])
      expect(report.retrieval_events.pluck(:query)).not_to include("coverage")
    end
  end

  it "records an event per chosen chunk and bumps its retrieval_count" do
    near = create_chunk(quiet, "near", embedding: axis(0))
    far = create_chunk(quiet, "far", embedding: axis(1, tilt: 1.0))

    retriever.call(report)
    retriever.call(Report.create!(window_from: 7.days.ago, window_to: Time.current))

    expect(report.retrieval_events.order(:rank).map { |event| [ event.chunk, event.rank ] }).to eq([ [ near, 1 ], [ far, 2 ] ])
    expect([ near.reload.retrieval_count, far.reload.retrieval_count ]).to eq([ 2, 2 ])
  end
end
