require "rails_helper"

RSpec.describe Projection::PcaProjector do
  subject(:projector) { described_class.new(window_start: 7.days.ago) }

  let(:topic) { Topic.create!(id: 1, title: "Topic", slug: "topic", url: "https://forum.test/t/1") }

  # A 384-d vector whose first two values are a and b; the rest are 0.
  def create_chunk(a, b, last_posted_at: 1.day.ago)
    topic.chunks.create!(header: "h", body_text: "#{a},#{b}", token_estimate: 1, content_hash: "#{a},#{b},#{last_posted_at.to_i}",
                         embedding: [ a, b ] + Array.new(382, 0.0), first_posted_at: last_posted_at, last_posted_at: last_posted_at)
  end

  def coordinates(chunks)
    chunks.map { |chunk| chunk.reload.then { [ it.x, it.y ] } }
  end

  context "with a tiny hand-made matrix: a wide cross, 4 wide and 2 tall" do
    let!(:chunks) { [ create_chunk(2.0, 0.0), create_chunk(-2.0, 0.0), create_chunk(0.0, 1.0), create_chunk(0.0, -1.0) ] }

    it "gives every chunk an x and y, scaled into [-1, 1] with the cross's proportions" do
      expect(projector.call).to eq(4)

      # PCA may flip an axis's sign, so compare absolute values.
      magnitudes = coordinates(chunks).map { |point| point.map(&:abs) }
      expected = [ [ 1.0, 0.0 ], [ 1.0, 0.0 ], [ 0.0, 0.5 ], [ 0.0, 0.5 ] ]
      magnitudes.flatten.zip(expected.flatten) { |actual, value| expect(actual).to be_within(1e-3).of(value) }
    end

    it "is deterministic: the same chunks give the same map" do
      projector.call
      first = coordinates(chunks)

      described_class.new(window_start: 7.days.ago).call

      expect(coordinates(chunks)).to eq(first)
    end
  end

  it "skips chunks outside the window and clears their old coordinates" do
    old = create_chunk(5.0, 5.0, last_posted_at: 30.days.ago)
    old.update!(x: 0.3, y: 0.3)
    create_chunk(1.0, 0.0)
    create_chunk(-1.0, 0.0)

    expect(projector.call).to eq(2)
    expect(coordinates([ old ])).to eq([ [ nil, nil ] ])
  end

  it "places a lone chunk at the centre" do
    chunk = create_chunk(1.0, 2.0)

    expect(projector.call).to eq(1)
    expect(coordinates([ chunk ])).to eq([ [ 0.0, 0.0 ] ])
  end

  it "does nothing without chunks in the window" do
    expect(projector.call).to eq(0)
  end
end
