module Llm
  # Calls Groq's OpenAI-compatible chat completions endpoint (E6). A and B go through the same client, so they share
  # model, temperature and token cap: only the prompt differs.
  class GroqClient
    BASE_URL = "https://api.groq.com".freeze
    TEMPERATURE = 0.3
    # gpt-oss models reason before answering, and reasoning tokens count toward the per-minute limit.
    REASONING_EFFORT = "low".freeze

    attr_reader :model

    def initialize(api_key:, model: ENV.fetch("GROQ_MODEL", "openai/gpt-oss-120b"),
                   max_completion_tokens: ENV.fetch("GROQ_MAX_COMPLETION_TOKENS", "1500").to_i)
      @model = model
      @max_completion_tokens = max_completion_tokens
      @connection = Faraday.new(url: BASE_URL, headers: { "Authorization" => "Bearer #{api_key}" },
                                request: { open_timeout: 5, timeout: 120 }) do |faraday|
        faraday.request :json
        faraday.response :raise_error
        faraday.response :json
      end
    end

    def provider
      "groq"
    end

    # Returns the final answer only; the reasoning comes back in a separate field and is ignored.
    def complete(system:, user:)
      body = @connection.post("/openai/v1/chat/completions", request_body(system, user)).body
      Rails.logger.info("Groq usage: #{body["usage"]&.slice("prompt_tokens", "completion_tokens", "total_tokens")}")
      final_content(body.dig("choices", 0))
    rescue Faraday::TooManyRequestsError => error
      raise RateLimitedError.new(retry_after: retry_after(error))
    end

    private

    def request_body(system, user)
      {
        model: @model,
        messages: [ { role: "system", content: system }, { role: "user", content: user } ],
        temperature: TEMPERATURE,
        max_completion_tokens: @max_completion_tokens,
        reasoning_effort: REASONING_EFFORT
      }
    end

    # A reasoning model can spend the whole token cap thinking and answer with nothing.
    def final_content(choice)
      content = choice&.dig("message", "content")
      raise "Groq returned no answer (finish_reason: #{choice&.fetch("finish_reason", nil)})" if content.blank?

      content
    end

    def retry_after(error)
      seconds = error.response_headers&.fetch("retry-after", nil)
      seconds&.to_f&.ceil
    end
  end
end
