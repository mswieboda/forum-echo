module Api
  class IngestRunsController < ApplicationController
    FIELDS = %i[id status started_at finished_at topics_seen posts_upserted chunks_embedded error_message].freeze

    def create
      run = IngestRun.create!
      IngestJob.perform_later(run)
      render json: run.slice(*FIELDS), status: :created
    end

    def show
      render json: IngestRun.find(params[:id]).slice(*FIELDS)
    end

    # Any status, so a page reloaded during an ingest picks up polling it. null before the first ingest.
    def latest
      render json: IngestRun.last&.slice(*FIELDS)
    end
  end
end
