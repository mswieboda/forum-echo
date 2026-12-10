module Embeddings
  # Talks to the embedder service (embedder/app/main.py), which returns 384-d bge-small vectors.
  class Client
    BATCH_SIZE = 32 # the embedder rejects more than 64 texts per request; smaller batches keep each request quick

    def initialize(base_url: ENV.fetch("EMBEDDER_URL", "http://embedder:8000"))
      @connection = Faraday.new(url: base_url, request: { open_timeout: 2, timeout: 30 }) do |faraday|
        faraday.request :json
        faraday.response :raise_error
        faraday.response :json
      end
    end

    # kind: "passage" for forum text, "query" for search queries (the embedder adds BGE's query instruction).
    # Returns one vector per text, in order, sending BATCH_SIZE texts per request.
    def embed(texts, kind: "passage")
      texts.each_slice(BATCH_SIZE).flat_map do |batch|
        @connection.post("/embed", { texts: batch, kind: kind }).body.fetch("vectors")
      end
    end

    def healthy?
      # Short timeout: /api/health should answer quickly even if the embedder hangs.
      @connection.get("/health") { |request| request.options.timeout = 2 }.success?
    rescue Faraday::Error
      false
    end
  end
end
