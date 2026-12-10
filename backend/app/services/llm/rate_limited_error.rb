module Llm
  # Groq answered 429: the free tier's per-minute (or per-day) limit was hit. retry_after is in seconds, or nil when
  # Groq didn't say.
  class RateLimitedError < StandardError
    attr_reader :retry_after

    def initialize(retry_after: nil)
      @retry_after = retry_after
      super("Groq free-tier limit hit, try again in #{retry_after || "a few"} s")
    end
  end
end
