namespace :forum do
  desc "Walking skeleton: embed 3 sentences, store them in pgvector, find the nearest one to a query, run a PCA"
  task smoke: :environment do
    sentences = [
      "Crystal 1.15 has been released with faster compile times",
      "My shard fails to compile with a segmentation fault",
      "I baked sourdough bread this weekend"
    ]
    query = "new version announcement"

    client = Embeddings::Client.new
    vectors = client.embed(sentences)
    query_vector = client.embed([ query ], kind: "query").first
    abort "forum:smoke FAILED: expected 384-d vectors, got #{vectors.first.size}" unless vectors.first.size == 384
    puts "Embedded #{sentences.size} sentences and 1 query (#{vectors.first.size} dimensions)"

    # A temporary table (dropped when this process ends) stands in for the chunks table that arrives in E4.
    ActiveRecord::Base.lease_connection.create_table(:smoke_sentences, temporary: true) do |t|
      t.text :body
      t.column :embedding, :vector, limit: 384
    end
    smoke_sentence = Class.new(ApplicationRecord) do
      self.table_name = "smoke_sentences"
      has_neighbors :embedding
    end
    sentences.zip(vectors).each { |body, embedding| smoke_sentence.create!(body: body, embedding: embedding) }

    neighbours = smoke_sentence.nearest_neighbors(:embedding, query_vector, distance: "cosine").to_a
    puts "\nCosine distance to \"#{query}\":"
    neighbours.each { |row| puts format("  %.3f  %s", row.neighbor_distance, row.body) }
    abort "forum:smoke FAILED: unexpected nearest neighbour" unless neighbours.first.body == sentences.first

    coordinates = Rumale::Decomposition::PCA.new(n_components: 2).fit_transform(Numo::DFloat.cast(vectors))
    abort "forum:smoke FAILED: PCA shape #{coordinates.shape}" unless coordinates.shape == [ sentences.size, 2 ]
    puts "\nPCA to 2-D:"
    sentences.each_with_index { |body, i| puts format("  (%6.3f, %6.3f)  %s", coordinates[i, 0], coordinates[i, 1], body) }

    puts "\nforum:smoke passed: Rails -> embedder -> pgvector -> Rumale all work together"
  end

  desc "Ingest the last INGEST_WINDOW_DAYS days of forum activity: topics, posts, embedded chunks and their 2-D map"
  task ingest: :environment do
    run = IngestRun.create!
    puts "Ingesting the last #{ENV.fetch("INGEST_WINDOW_DAYS", "7")} days from #{Discourse::Client.new.base_url} " \
         "(up to #{ENV.fetch("MAX_TOPICS_PER_RUN", "100")} topics, about 1 request/s)..."
    IngestJob.perform_now(run)
    run.reload
    abort "forum:ingest FAILED: #{run.error_message}" if run.failed?
    puts "IngestRun ##{run.id} #{run.status} in #{(run.finished_at - run.started_at).round}s: " \
         "#{run.topics_seen} topics seen, #{run.posts_upserted} posts inserted or updated, " \
         "#{run.chunks_embedded} chunks embedded"
    puts "Database now holds #{Topic.count} topics and #{Post.count} posts " \
         "(#{Post.where(context_only: true).count} of them first posts kept as context)"
    puts "Chunks: #{Chunk.count} stored, #{Chunk.in_window.count} in the window, " \
         "#{Chunk.where.not(x: nil).count} placed on the 2-D map"
  end
end
