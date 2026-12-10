module Projection
  # Squashes the in-window chunks' 384-d embeddings to 2-D with PCA and saves them as x, y in [-1, 1] (E3), for the
  # map in E9. Refit after every ingest, even one that embedded nothing: the window slides, so the set of chunks changes.
  class PcaProjector
    # Rumale's default "fpt" solver starts from random numbers: a fixed seed makes the map deterministic. Its default
    # tolerance (1e-4) leaves visible error on small inputs; a tighter one still fits hundreds of chunks in ~0.1 s.
    PCA_OPTIONS = { n_components: 2, solver: "fpt", random_seed: 42, tol: 1e-10, max_iter: 1000 }.freeze

    def initialize(window_start: Ingestion.window_start)
      @window_start = window_start
    end

    # Returns how many chunks were placed on the map.
    def call
      chunks = Chunk.in_window(@window_start).order(:id).pluck(:id, :embedding)
      return 0 if chunks.empty?

      ids, vectors = chunks.transpose
      save(ids, project(vectors))
      ids.size
    end

    private

    # PCA needs at least 2 points, so a lone chunk goes in the centre.
    def project(vectors)
      return [ [ 0.0, 0.0 ] ] if vectors.one?

      points = Rumale::Decomposition::PCA.new(**PCA_OPTIONS).fit_transform(Numo::DFloat.cast(vectors))
      (points / points.abs.max).to_a # one factor for both axes keeps the map's proportions
    end

    def save(ids, points)
      Chunk.transaction do
        # Coordinates from an earlier fit don't line up with this one.
        Chunk.where.not(id: ids).where.not(x: nil).update_all(x: nil, y: nil)
        ids.zip(points) { |id, (x, y)| Chunk.where(id: id).update_all(x: x, y: y) }
      end
    end
  end
end
