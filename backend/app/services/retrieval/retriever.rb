module Retrieval
  # Chooses Variant B's evidence (E5) and records what it chose (R3c):
  # 1. each seed query finds its k nearest in-window chunks (cosine distance); a chunk found by several queries keeps
  #    its best distance;
  # 2. coverage guard (D12): each of the most active topics puts one chunk in first, its best hit or, if no query
  #    found it, its most recent chunk;
  # 3. the rest of the token budget is filled by distance, skipping a chunk that no longer fits;
  # 4. one retrieval_event per chosen chunk, and its retrieval_count goes up by one.
  class Retriever
    SEED_QUERIES = [
      "new releases, announcements and roadmap",
      "bugs, errors and help requests",
      "shards, libraries and tooling",
      "language design proposals and debates"
    ].freeze
    NEIGHBOURS_PER_QUERY = 8
    GUARDED_TOPICS = 3
    COVERAGE_QUERY = "coverage".freeze

    Hit = Data.define(:chunk, :query, :distance)

    def initialize(embeddings: Embeddings::Client.new, queries: SEED_QUERIES,
                   token_budget: ENV.fetch("RAG_TOKEN_BUDGET", "2500").to_i)
      @embeddings = embeddings
      @queries = queries
      @token_budget = token_budget
    end

    def call(report)
      chunks = Chunk.in_window(report.window_from).includes(:topic)
      hits = query_hits(chunks)
      guard = guard_hits(chunks, hits, report.window_from)
      selected = within_budget(guard + (hits - guard))
      record(report, selected)
      RetrievedContext.new(chunks: selected.map(&:chunk))
    end

    private

    # Best hit per chunk, closest first.
    def query_hits(chunks)
      vectors = @embeddings.embed(@queries, kind: "query")
      hits = @queries.zip(vectors).flat_map do |query, vector|
        chunks.nearest_neighbors(:embedding, vector, distance: "cosine").first(NEIGHBOURS_PER_QUERY)
              .map { |chunk| Hit.new(chunk, query, chunk.neighbor_distance) }
      end
      hits.group_by { |hit| hit.chunk.id }.values.map { |same_chunk| same_chunk.min_by(&:distance) }.sort_by(&:distance)
    end

    def guard_hits(chunks, hits, window_from)
      most_active_topic_ids(window_from).filter_map do |topic_id|
        hits.find { |hit| hit.chunk.topic_id == topic_id } || latest_chunk_hit(chunks, topic_id)
      end
    end

    # Most posts in the window; the most recently bumped topic wins a tie.
    def most_active_topic_ids(window_from)
      Topic.joins(:posts).where(posts: { posted_at: window_from.. })
           .group(:id).order(Arel.sql("COUNT(posts.id) DESC"), bumped_at: :desc).limit(GUARDED_TOPICS).pluck(:id)
    end

    def latest_chunk_hit(chunks, topic_id)
      chunk = chunks.where(topic_id: topic_id).order(last_posted_at: :desc, id: :desc).first
      chunk && Hit.new(chunk, COVERAGE_QUERY, nil)
    end

    def within_budget(hits)
      used = 0
      hits.select do |hit|
        fits = used + hit.chunk.token_estimate <= @token_budget
        used += hit.chunk.token_estimate if fits
        fits
      end
    end

    def record(report, hits)
      Chunk.transaction do
        hits.each.with_index(1) do |hit, rank|
          report.retrieval_events.create!(chunk: hit.chunk, query: hit.query, rank: rank, distance: hit.distance)
        end
        Chunk.update_counters(hits.map { |hit| hit.chunk.id }, retrieval_count: 1)
      end
    end
  end
end
