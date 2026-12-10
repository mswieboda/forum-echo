require "rails_helper"

# Topic 5168 (trimmed): /t/5168.json includes posts #1 and #2 (2022); its stream also lists
# #49 (2025-01, id 30345), #50 (2025-02, id 30573) and #51 (2026-12-08, id 36411).
RSpec.describe Discourse::TopicFetcher do
  def fetch(topic_id, window_start:)
    described_class.new(client: discourse_client, window_start: Time.zone.parse(window_start), batch_size: 2)
                   .call(topic_id).map { |post| post["post_number"] }
  end

  before do
    stub_discourse("/t/5168.json", "topic_5168")
    stub_discourse_posts(5168, "topic_5168_posts")
  end

  it "fetches the missing posts newest first and stops at a batch that reaches before the window" do
    expect(fetch(5168, window_start: "2026-12-01T00:00:00Z")).to contain_exactly(1, 2, 51, 50)
    expect(a_posts_request(5168, [ 36411, 30573 ])).to have_been_made
    expect(a_posts_request(5168, [ 30345 ])).not_to have_been_made
  end

  it "keeps fetching batches while they are all inside the window" do
    expect(fetch(5168, window_start: "2020-01-01T00:00:00Z")).to contain_exactly(1, 2, 49, 50, 51)
    expect(a_posts_request(5168, [ 30345 ])).to have_been_made
  end

  it "makes no extra requests when the topic detail already holds every post" do
    stub_discourse("/t/9605.json", "topic_9605")

    expect(fetch(9605, window_start: "2026-12-01T00:00:00Z")).to eq([ 1, 2, 3, 4, 5, 6 ])
    expect(a_request(:get, %r{/t/9605/posts\.json})).not_to have_been_made
  end
end
