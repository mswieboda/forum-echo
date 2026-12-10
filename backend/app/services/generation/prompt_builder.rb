module Generation
  # Builds the system and user messages for one variant (E6). A and B get the same system prompt and the same
  # template; only the context block differs: B gets the retrieved chunks, A is told to use general knowledge.
  # The prompt files in app/prompts are versioned by name, so a new wording is a new file.
  class PromptBuilder
    PROMPTS_DIR = Rails.root.join("app/prompts")
    VERSION = "community_voices_v1".freeze

    def initialize(version: VERSION)
      @system = PROMPTS_DIR.join("#{version}_system.md").read
      @template = ERB.new(PROMPTS_DIR.join("#{version}.md.erb").read, trim_mode: "-")
    end

    # context: a Retrieval::RetrievedContext for Variant B, nil for Variant A.
    def call(report, context: nil)
      user = @template.result_with_hash(from: report.window_from.to_date.iso8601, to: report.window_to.to_date.iso8601,
                                        context: context)
      { system: @system, user: user }
    end
  end
end
