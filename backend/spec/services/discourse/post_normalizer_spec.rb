require "rails_helper"

RSpec.describe Discourse::PostNormalizer do
  subject(:normalizer) { described_class.new }

  let(:recorded_posts) { discourse_fixture("topic_9605").dig("post_stream", "posts") }

  def raw_post(cooked, **overrides)
    { "id" => 1, "post_number" => 2, "username" => "ana", "user_id" => 5, "post_type" => 1,
      "created_at" => "2026-12-08T12:00:00Z", "reply_to_post_number" => 1, "cooked" => cooked,
      "actions_summary" => [] }.merge(overrides)
  end

  it "keeps the post's metadata" do
    attributes = normalizer.call(recorded_posts.first)

    expect(attributes).to include(id: 36410, post_number: 1, author: "jneen", like_count: 0,
                                  posted_at: Time.zone.parse("2026-12-08T12:54:01.395Z"), automated: false)
  end

  it "turns cooked HTML into plain text with code blocks fenced" do
    body_text = normalizer.call(recorded_posts.third)[:body_text]

    expect(body_text).to start_with("Something like this?\n\n```\nmacro pack(numbers)\n")
    expect(body_text).to end_with("0x89_u8 }\n```")
    expect(body_text).not_to include("<")
  end

  it "keeps angle brackets inside code blocks" do
    cooked = '<pre><code class="lang-cr">render "&lt;div&gt;#{name}&lt;/div&gt;"</code></pre>'

    expect(normalizer.call(raw_post(cooked))[:body_text]).to eq("```\nrender \"<div>\#{name}</div>\"\n```")
  end

  it "drops quoted replies and images" do
    cooked = '<aside class="quote"><blockquote><p>the quoted reply</p></blockquote></aside>' \
             '<p>My answer <img src="/smile.png" alt=":smile:"></p>' \
             '<div class="lightbox-wrapper"><a><img src="/shot.png"><span>shot.png 800×600</span></a></div>'

    expect(normalizer.call(raw_post(cooked))[:body_text]).to eq("My answer")
  end

  it "reads the like count and fingerprints the body" do
    attributes = normalizer.call(raw_post("<p>Hi</p>", "actions_summary" => [ { "id" => 2, "count" => 3 } ]))

    expect(attributes).to include(like_count: 3, content_hash: Digest::SHA256.hexdigest("Hi"))
  end

  it "flags system users and non-regular posts as automated" do
    expect(normalizer.call(raw_post("<p>Hi</p>", "user_id" => -1))[:automated]).to be(true)
    expect(normalizer.call(raw_post("", "post_type" => 3))[:automated]).to be(true)
  end
end
