module Chunking
  # Brings a topic's stored chunks in line with the posts selected for it in this run (E3), matching by content_hash:
  # - a chunk whose hash is already stored is kept as it is (no re-embedding);
  # - a new hash is embedded and inserted;
  # - the topic's stored chunks whose hash disappeared are deleted, and their retrieval_events with them (FK cascade).
  class TopicRechunker
    def initialize(embeddings: Embeddings::Client.new, chunker: Chunker.new)
      @embeddings = embeddings
      @chunker = chunker
    end

    # Returns how many chunks were newly embedded.
    def call(topic, posts)
      chunks = @chunker.call(topic, posts).uniq(&:content_hash) # two identical pieces would break the unique index
      stored_hashes = topic.chunks.pluck(:content_hash)
      new_chunks = chunks.reject { |chunk| stored_hashes.include?(chunk.content_hash) }
      embed(new_chunks) # before the transaction: no database lock is held while the embedder works

      Chunk.transaction do
        new_chunks.each(&:save!)
        topic.chunks.where.not(content_hash: chunks.map(&:content_hash)).delete_all
      end
      new_chunks.size
    end

    private

    def embed(chunks)
      return if chunks.empty?

      vectors = @embeddings.embed(chunks.map(&:text))
      chunks.zip(vectors) { |chunk, vector| chunk.embedding = vector }
    end
  end
end
