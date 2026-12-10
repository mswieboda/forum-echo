# Serves the trimmed, recorded Discourse responses in spec/fixtures/discourse through WebMock.
module DiscourseStubs
  BASE_URL = "https://forum.test".freeze
  JSON_HEADERS = { "Content-Type" => "application/json" }.freeze

  def discourse_client
    Discourse::Client.new(base_url: BASE_URL, min_interval: 0)
  end

  def discourse_fixture(name)
    JSON.parse(Rails.root.join("spec/fixtures/discourse/#{name}.json").read)
  end

  def stub_discourse(path, fixture, query: nil)
    request = stub_request(:get, "#{BASE_URL}#{path}")
    request = request.with(query: query) if query
    request.to_return(headers: JSON_HEADERS, body: discourse_fixture(fixture).to_json)
  end

  def stub_latest_page(page, fixture)
    stub_discourse("/latest.json", fixture, query: { page: page.to_s })
  end

  # Answers /t/{id}/posts.json with only the posts whose ids were asked for, like Discourse does.
  def stub_discourse_posts(topic_id, fixture)
    posts = discourse_fixture(fixture).dig("post_stream", "posts")
    stub_request(:get, "#{BASE_URL}/t/#{topic_id}/posts.json").with(query: hash_including({})).to_return do |request|
      ids = WebMock::Util::QueryMapper.query_to_values(request.uri.query).fetch("post_ids").map(&:to_i)
      { headers: JSON_HEADERS, body: { post_stream: { posts: posts.select { |post| ids.include?(post["id"]) } } }.to_json }
    end
  end

  def a_posts_request(topic_id, ids)
    a_request(:get, "#{BASE_URL}/t/#{topic_id}/posts.json").with(query: { post_ids: ids.map(&:to_s) })
  end
end

RSpec.configure { |config| config.include DiscourseStubs }
