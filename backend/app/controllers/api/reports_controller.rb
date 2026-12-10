module Api
  class ReportsController < ApplicationController
    FIELDS = %i[id status window_from window_to llm_provider model no_rag_markdown rag_markdown error_message
                retry_after_seconds].freeze

    def create
      report = Report.create!(window_from: Ingestion.window_start, window_to: Time.current)
      GenerateReportJob.perform_later(report)
      render json: report.slice(*FIELDS), status: :created
    end

    def show
      render json: Report.find(params[:id]).slice(*FIELDS)
    end

    # Only a complete A/B pair is worth showing on page load. null before the first successful Generate.
    def latest
      render json: Report.succeeded.last&.slice(*FIELDS)
    end
  end
end
