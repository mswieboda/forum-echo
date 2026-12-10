module Discourse
  # Turns one raw Discourse post into the attributes we store: plain text instead of "cooked" HTML,
  # without quoted replies or images, and with code blocks fenced so they stay recognisable.
  class PostNormalizer
    REGULAR_POST_TYPE = 1 # other types are moderator actions, "closed this topic" notices, whispers
    LIKE_ACTION_ID = 2
    DROPPED_ELEMENTS = "aside.quote, blockquote, img, .lightbox-wrapper".freeze

    def call(raw_post)
      body_text = plain_text(raw_post["cooked"])
      {
        id: raw_post["id"],
        post_number: raw_post["post_number"],
        reply_to_post_number: raw_post["reply_to_post_number"],
        author: raw_post["username"],
        posted_at: Time.zone.parse(raw_post["created_at"]),
        like_count: like_count(raw_post),
        body_text: body_text,
        content_hash: Digest::SHA256.hexdigest(body_text),
        automated: automated?(raw_post)
      }
    end

    private

    def plain_text(cooked)
      html = Nokogiri::HTML.fragment(cooked.to_s)
      html.css(DROPPED_ELEMENTS).remove
      # A text node, not a String: replace would parse a String as HTML and drop "<T>"-like code.
      html.css("pre").each { |pre| pre.replace(html.document.create_text_node("\n```\n#{pre.text.chomp}\n```\n")) }
      html.css("br").each { |br| br.replace("\n") }
      html.text.gsub(/[ \t]+$/, "").gsub(/\n{3,}/, "\n\n").strip
    end

    def like_count(raw_post)
      raw_post.fetch("actions_summary", []).find { |action| action["id"] == LIKE_ACTION_ID }&.fetch("count", 0) || 0
    end

    # System users (system, discobot) have negative ids.
    def automated?(raw_post)
      raw_post["post_type"] != REGULAR_POST_TYPE || raw_post["user_id"].to_i <= 0
    end
  end
end
