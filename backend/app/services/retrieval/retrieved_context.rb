module Retrieval
  # The chunks chosen for Variant B, in the order they go into the prompt. Each chunk's topic gives the title and URL
  # the LLM cites.
  RetrievedContext = Data.define(:chunks) do
    def token_estimate
      chunks.sum(&:token_estimate)
    end
  end
end
