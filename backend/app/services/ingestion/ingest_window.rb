module Ingestion
  # Pulls the window's forum activity into topics and posts (E2). Re-running is idempotent: rows are
  # upserted by Discourse id, and a post is only written when its content_hash, likes or context flag changed.
  class IngestWindow
    def initialize(client: Discourse::Client.new, window_start: Ingestion.window_start,
                   max_topics: ENV.fetch("MAX_TOPICS_PER_RUN", "100").to_i,
                   max_posts: ENV.fetch("MAX_POSTS_PER_TOPIC", "50").to_i)
      @client = client
      @window_start = window_start
      @max_topics = max_topics
      @selector = PostSelector.new(window_start: window_start, max_posts: max_posts)
      @normalizer = Discourse::PostNormalizer.new
    end

    # Returns the counts an IngestRun records.
    def call
      category_names = @client.category_names
      topics = Discourse::RecentTopics.new(client: @client, window_start: @window_start, max_topics: @max_topics).call
      posts_upserted = topics.sum { |summary| ingest_topic(summary, category_names) }
      { topics_seen: topics.size, posts_upserted: posts_upserted }
    end

    private

    def ingest_topic(summary, category_names)
      raw_posts = Discourse::TopicFetcher.new(client: @client, window_start: @window_start).call(summary["id"])
      posts = @selector.call(raw_posts.map { |raw_post| @normalizer.call(raw_post) })
      return 0 if posts.empty?

      Topic.transaction do
        topic = upsert_topic(summary, category_names)
        posts.count { |attributes| upsert_post(topic, attributes) }
      end
    end

    def upsert_topic(summary, category_names)
      topic = Topic.find_or_initialize_by(id: summary["id"])
      topic.update!(
        title: summary["title"],
        slug: summary["slug"],
        category: category_names[summary["category_id"]],
        tags: summary["tags"].map { |tag| tag["name"] },
        created_at: summary["created_at"],
        bumped_at: summary["bumped_at"],
        posts_count: summary["posts_count"],
        url: "#{@client.base_url}/t/#{summary["slug"]}/#{summary["id"]}"
      )
      topic
    end

    # true when the post was inserted or updated.
    def upsert_post(topic, attributes)
      post = Post.find_or_initialize_by(id: attributes[:id]) # by id alone: moderators can move posts between topics
      post.assign_attributes(attributes.except(:automated).merge(topic: topic))
      post.changed? && post.save!
    end
  end
end
