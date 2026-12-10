require "rails_helper"

# Page 0 holds a pinned 2018 topic and two topics bumped on 2026-12-08; page 1 holds topics bumped on
# 2026-11-23 and 2026-11-22.
RSpec.describe Discourse::RecentTopics do
  def recent_topic_ids(window_start:, max_topics: 100)
    described_class.new(client: discourse_client, window_start: Time.zone.parse(window_start), max_topics: max_topics)
                   .call.map { |topic| topic["id"] }
  end

  before do
    stub_latest_page(0, "latest_page_0")
    stub_latest_page(1, "latest_page_1")
  end

  it "stops paging at the first topic bumped before the window" do
    expect(recent_topic_ids(window_start: "2026-11-23T00:00:00Z")).to eq([ 9605, 5168, 9244 ])
    expect(a_request(:get, %r{/latest\.json\?page=2})).not_to have_been_made
  end

  it "skips old pinned topics without stopping" do
    expect(recent_topic_ids(window_start: "2026-12-02T00:00:00Z")).to eq([ 9605, 5168 ])
  end

  it "stops at max_topics without fetching another page" do
    expect(recent_topic_ids(window_start: "2026-11-01T00:00:00Z", max_topics: 2)).to eq([ 9605, 5168 ])
    expect(a_request(:get, %r{/latest\.json\?page=1})).not_to have_been_made
  end

  it "stops after the last page" do
    last_page = discourse_fixture("latest_page_0").tap { |body| body["topic_list"].delete("more_topics_url") }
    stub_request(:get, "#{DiscourseStubs::BASE_URL}/latest.json?page=0")
      .to_return(headers: DiscourseStubs::JSON_HEADERS, body: last_page.to_json)

    expect(recent_topic_ids(window_start: "2026-01-01T00:00:00Z")).to eq([ 9605, 5168 ])
    expect(a_request(:get, %r{/latest\.json\?page=1})).not_to have_been_made
  end
end
