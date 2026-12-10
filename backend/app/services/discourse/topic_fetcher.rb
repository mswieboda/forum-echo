module Discourse
  # Returns a topic's raw posts that can fall inside the window. /t/{id}.json only includes the first
  # ~20 posts, so the rest are fetched in batches, newest first, until a batch reaches back before the window.
  class TopicFetcher
    BATCH_SIZE = 20

    def initialize(window_start:, client: Client.new, batch_size: BATCH_SIZE)
      @client = client
      @window_start = window_start
      @batch_size = batch_size
    end

    def call(topic_id)
      post_stream = @client.topic(topic_id).fetch("post_stream")
      posts = post_stream["posts"]
      missing_ids = post_stream["stream"] - posts.map { |post| post["id"] }
      missing_ids.reverse.each_slice(@batch_size) do |ids|
        batch = @client.posts(topic_id, ids)
        posts += batch
        break if batch.any? { |post| Time.zone.parse(post["created_at"]) < @window_start }
      end
      posts
    end
  end
end
