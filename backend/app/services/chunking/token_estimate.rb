module Chunking
  # A rough token count: about 4 characters of English per token. Good enough for packing chunks and the
  # RAG budget, and it needs no tokenizer.
  module TokenEstimate
    CHARS_PER_TOKEN = 4

    def self.for(text)
      (text.length / CHARS_PER_TOKEN.to_f).ceil
    end
  end
end
