require "rails_helper"

RSpec.describe Ingestion::PostSelector do
  let(:window_start) { Time.zone.parse("2026-12-02T00:00:00Z") }
  let(:recent) { window_start + 1.day }
  let(:old) { window_start - 1.year }

  def post(number, posted_at, body: "A reply that is long enough to keep", likes: 0, automated: false)
    { post_number: number, posted_at: posted_at, body_text: body, like_count: likes, automated: automated }
  end

  def select(posts, max_posts: 50)
    described_class.new(window_start: window_start, max_posts: max_posts).call(posts)
  end

  it "keeps only replies created inside the window" do
    selected = select([ post(1, recent), post(2, old), post(3, recent) ])

    expect(selected.map { |kept| kept[:post_number] }).to eq([ 1, 3 ])
  end

  it "keeps an old first post as context when the topic has recent replies" do
    selected = select([ post(2, recent), post(1, old) ])

    expect(selected.map { |kept| [ kept[:post_number], kept[:context_only] ] }).to eq([ [ 1, true ], [ 2, false ] ])
  end

  it "keeps a first post from inside the window as a normal post" do
    expect(select([ post(1, recent) ])).to contain_exactly(include(post_number: 1, context_only: false))
  end

  it "keeps nothing when no post falls inside the window" do
    expect(select([ post(1, old), post(2, old) ])).to eq([])
  end

  it "skips automated and very short replies" do
    selected = select([ post(1, old), post(2, recent, body: "thanks!"), post(3, recent, automated: true) ])

    expect(selected).to eq([])
  end

  it "caps the posts at max_posts: the first post, the most recent half and the most-liked rest" do
    likes = { 3 => 10, 7 => 5 }
    replies = (2..9).map { |number| post(number, recent + number.minutes, likes: likes.fetch(number, 0)) }

    selected = select([ post(1, old), *replies ], max_posts: 5)

    expect(selected.map { |kept| kept[:post_number] }).to eq([ 1, 3, 7, 8, 9 ])
  end
end
