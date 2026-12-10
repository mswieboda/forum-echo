module Discourse
  # Pages through /latest.json (sorted by bump time) and returns the topics bumped inside the window,
  # stopping at the first topic bumped before it, or at max_topics.
  class RecentTopics
    def initialize(window_start:, max_topics:, client: Client.new)
      @client = client
      @window_start = window_start
      @max_topics = max_topics
    end

    def call
      topics = []
      (0..).each do |page|
        topic_list = @client.latest_topics(page: page)
        topic_list["topics"].each do |topic|
          if bumped_before_window?(topic)
            next if topic["pinned"] # pinned topics sit at the top whatever their age
            return topics
          end
          topics << topic
          return topics if topics.size >= @max_topics
        end
        return topics unless topic_list["more_topics_url"]
      end
    end

    private

    def bumped_before_window?(topic)
      Time.zone.parse(topic["bumped_at"]) < @window_start
    end
  end
end
