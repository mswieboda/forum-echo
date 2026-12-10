require "rails_helper"

RSpec.describe Discourse::Client do
  subject(:client) { described_class.new(base_url: DiscourseStubs::BASE_URL, min_interval: 0) }

  before { allow(client).to receive(:sleep) }

  describe "#latest_topics" do
    it "returns the page's topic list, sent with a generic User-Agent" do
      stub = stub_latest_page(0, "latest_page_0").with(headers: { "User-Agent" => "forum-echo/0.1" })

      topic_list = client.latest_topics(page: 0)

      expect(stub).to have_been_requested
      expect(topic_list["topics"].map { |topic| topic["id"] }).to eq([ 7, 9605, 5168 ])
      expect(topic_list["more_topics_url"]).to be_present
    end
  end

  describe "#posts" do
    it "asks for the given post ids and returns those posts" do
      stub_discourse_posts(5168, "topic_5168_posts")

      posts = client.posts(5168, [ 36411, 30573 ])

      expect(posts.map { |post| post["post_number"] }).to contain_exactly(50, 51)
      expect(a_posts_request(5168, [ 36411, 30573 ])).to have_been_made
    end
  end

  describe "#category_names" do
    it "maps category ids to names, subcategories included" do
      stub_discourse("/categories.json", "categories", query: { include_subcategories: "true" })

      expect(client.category_names).to include(11 => "Help & Support", 7 => "Community", 52 => "Package Maintainers")
    end
  end

  describe "politeness" do
    it "waits between requests so it sends at most one per min_interval" do
      throttled = described_class.new(base_url: DiscourseStubs::BASE_URL, min_interval: 1.0)
      allow(throttled).to receive(:sleep)
      stub_discourse("/t/9605.json", "topic_9605")

      2.times { throttled.topic(9605) }

      expect(throttled).to have_received(:sleep).once.with(a_value_within(0.1).of(1.0))
    end

    it "retries a 429 after the forum's Retry-After" do
      stub_request(:get, "#{DiscourseStubs::BASE_URL}/t/9605.json")
        .to_return({ status: 429, headers: { "Retry-After" => "5" } },
                   { headers: DiscourseStubs::JSON_HEADERS, body: discourse_fixture("topic_9605").to_json })

      expect(client.topic(9605)["id"]).to eq(9605)
      expect(client).to have_received(:sleep).with(5)
    end

    it "backs off exponentially when Retry-After is a date rather than seconds" do
      stub_request(:get, "#{DiscourseStubs::BASE_URL}/t/9605.json")
        .to_return({ status: 429, headers: { "Retry-After" => "Wed, 09 Dec 2026 20:00:00 GMT" } },
                   { headers: DiscourseStubs::JSON_HEADERS, body: discourse_fixture("topic_9605").to_json })

      client.topic(9605)

      expect(client).to have_received(:sleep).with(2)
    end

    it "backs off exponentially on 5xx and gives up after max_retries" do
      stub_request(:get, "#{DiscourseStubs::BASE_URL}/t/9605.json").to_return(status: 503)

      expect { client.topic(9605) }.to raise_error(Faraday::ServerError)
      expect(client).to have_received(:sleep).with(2).ordered
      expect(client).to have_received(:sleep).with(4).ordered
      expect(client).to have_received(:sleep).with(8).ordered
      expect(a_request(:get, "#{DiscourseStubs::BASE_URL}/t/9605.json")).to have_been_made.times(4)
    end
  end
end
