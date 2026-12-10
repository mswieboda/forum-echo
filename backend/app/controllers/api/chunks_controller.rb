module Api
  class ChunksController < ApplicationController
    DEFAULT_LIMIT = 20
    MAX_LIMIT = 100

    def top
      chunks = Chunk.most_retrieved.includes(:topic).limit(limit)
      render json: chunks.map { |chunk| row(chunk) }
    end

    private

    def limit
      params.fetch(:limit, DEFAULT_LIMIT).to_i.clamp(1, MAX_LIMIT)
    end

    # The chunks the report on screen used, so the page can highlight them. None without a report_id.
    def used_ids
      return [] if params[:report_id].blank?

      @used_ids ||= RetrievalEvent.where(report_id: params[:report_id]).distinct.pluck(:chunk_id)
    end

    def row(chunk)
      { id: chunk.id, retrieval_count: chunk.retrieval_count, topic_title: chunk.topic.title,
        topic_url: chunk.topic.url, snippet: chunk.snippet, used_by_report: used_ids.include?(chunk.id) }
    end
  end
end
