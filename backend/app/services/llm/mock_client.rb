module Llm
  # Stands in for Groq when GROQ_API_KEY is blank, so the whole pipeline runs without a key. It answers in the
  # report's section layout, labeled MOCK, and lists the topics it finds in the prompt's "Source:" lines: Variant B's
  # answer shows which retrieved topics were sent, Variant A's shows that none were.
  class MockClient
    SOURCE_LINE = /^Source: \[(?<title>.+)\]\(.+\)$/

    def provider
      "mock"
    end

    def model
      "mock"
    end

    def complete(system:, user:)
      <<~MARKDOWN
        # Crystal Community Voices (MOCK)

        ## The week in one line
        MOCK answer: no LLM was called (GROQ_API_KEY is empty).

        ## What the community talked about (last 7 days)
        ### Topics in the prompt
        #{topic_lines(user)}

        ## What we expect next week
        - **MOCK prediction**: set GROQ_API_KEY to get a real one (confidence: low)
      MARKDOWN
    end

    private

    def topic_lines(prompt)
      titles = prompt.scan(SOURCE_LINE).flatten.uniq
      return "- none: this prompt had no forum context" if titles.empty?

      titles.map { |title| "- #{title}" }.join("\n")
    end
  end
end
