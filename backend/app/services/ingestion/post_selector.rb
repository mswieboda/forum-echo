module Ingestion
  # Decides which of a topic's normalized posts to keep:
  # - replies created inside the window, minus automated posts and very short ones ("+1", "thanks!");
  # - the topic's first post, always, as context_only when it is older than the window;
  # - at most max_posts in total: the first post, then the most recent half and the most-liked rest.
  # Returns [] when nothing in the topic falls inside the window.
  class PostSelector
    MIN_BODY_LENGTH = 20

    def initialize(window_start:, max_posts:)
      @window_start = window_start
      @max_posts = max_posts
    end

    def call(posts)
      first_post, *replies = posts.sort_by { |post| post[:post_number] }
      recent_replies = replies.select { |post| in_window?(post) && worth_keeping?(post) }
      return [] if first_post.nil? || (recent_replies.empty? && !in_window?(first_post))

      [ first_post.merge(context_only: !in_window?(first_post)),
        *cap(recent_replies).map { |post| post.merge(context_only: false) } ]
    end

    private

    def in_window?(post)
      post[:posted_at] >= @window_start
    end

    def worth_keeping?(post)
      !post[:automated] && post[:body_text].length >= MIN_BODY_LENGTH
    end

    def cap(replies)
      limit = @max_posts - 1 # the first post takes one slot
      return replies if replies.size <= limit

      most_recent = replies.max_by(limit - limit / 2) { |post| post[:posted_at] }
      most_liked = (replies - most_recent).max_by(limit / 2) { |post| post[:like_count] }
      (most_recent + most_liked).sort_by { |post| post[:post_number] }
    end
  end
end
