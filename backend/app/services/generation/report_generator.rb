module Generation
  # Fills one Report with both variants (E6): A (no RAG) first, then retrieval and B (RAG), one after the other so the
  # two calls don't hit Groq's per-minute token limit at the same time. Each Markdown is saved as soon as it arrives,
  # so a failure in B keeps A.
  class ReportGenerator
    def initialize(llm: Llm.client, retriever: Retrieval::Retriever.new, prompt_builder: PromptBuilder.new)
      @llm = llm
      @retriever = retriever
      @prompt_builder = prompt_builder
    end

    def call(report)
      # Fail before spending any tokens: without chunks there is nothing for B to retrieve.
      raise "No chunks in the window: run forum:ingest first" unless Chunk.in_window(report.window_from).exists?

      report.update!(llm_provider: @llm.provider, model: @llm.model)
      report.update!(no_rag_markdown: @llm.complete(**@prompt_builder.call(report)))
      context = @retriever.call(report)
      report.update!(rag_markdown: @llm.complete(**@prompt_builder.call(report, context: context)))
    end
  end
end
