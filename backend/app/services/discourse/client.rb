module Discourse
  # Reads the forum's public JSON API politely: a generic User-Agent, at most one request per
  # min_interval seconds, and retries with backoff when the forum answers 429 or 5xx.
  class Client
    USER_AGENT = "forum-echo/0.1".freeze
    MAX_BACKOFF_SECONDS = 60

    attr_reader :base_url

    def initialize(base_url: ENV.fetch("DISCOURSE_BASE_URL", "https://forum.crystal-lang.org"),
                   min_interval: 1.0, max_retries: 3)
      @base_url = base_url
      @min_interval = min_interval
      @max_retries = max_retries
      @connection = Faraday.new(url: base_url, headers: { "User-Agent" => USER_AGENT },
                                request: { open_timeout: 5, timeout: 30 }) do |faraday|
        faraday.response :raise_error
        faraday.response :json
      end
    end

    # One page of topics, most recently bumped first: { "topics" => [...], "more_topics_url" => ... }
    def latest_topics(page:)
      get("/latest.json", page: page).fetch("topic_list")
    end

    # Topic detail. Its post_stream holds the first ~20 posts and the ids of all of them ("stream").
    def topic(id)
      get("/t/#{id}.json")
    end

    def posts(topic_id, post_ids)
      get("/t/#{topic_id}/posts.json", post_ids: post_ids).dig("post_stream", "posts")
    end

    # { category_id => name }, subcategories included.
    def category_names
      categories = get("/categories.json", include_subcategories: true).dig("category_list", "categories")
      categories.flat_map { |category| [ category, *category["subcategory_list"] ] }
                .to_h { |category| [ category["id"], category["name"] ] }
    end

    private

    def get(path, params = {})
      attempt = 0
      begin
        throttle
        @connection.get(path, params).body
      rescue Faraday::TooManyRequestsError, Faraday::ServerError => error
        attempt += 1
        raise if attempt > @max_retries
        sleep(backoff_seconds(error, attempt))
        retry
      end
    end

    def throttle
      wait = @last_request_at && @min_interval - (monotonic_now - @last_request_at)
      sleep(wait) if wait&.positive?
      @last_request_at = monotonic_now
    end

    # Honour the forum's Retry-After when it sends seconds, otherwise back off exponentially (2, 4, 8 s).
    def backoff_seconds(error, attempt)
      retry_after = error.response_headers&.fetch("retry-after", nil).to_i
      [ retry_after.positive? ? retry_after : 2**attempt, MAX_BACKOFF_SECONDS ].min
    end

    def monotonic_now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
