# Runs one ingest and records its progress and outcome on the IngestRun, which the UI polls.
# The daily schedule (IngestSchedule) enqueues it without a run, so it creates its own, just as the Ingest button does.
class IngestJob < ApplicationJob
  def perform(ingest_run = IngestRun.create!)
    ingest_run.update!(status: :running, started_at: Time.current)
    counts = Ingestion::IngestWindow.new.call
    ingest_run.update!(status: :succeeded, finished_at: Time.current, **counts)
  rescue StandardError => error
    Rails.logger.error("IngestJob failed: #{error.class}: #{error.message}")
    ingest_run.update!(status: :failed, finished_at: Time.current, error_message: "#{error.class}: #{error.message}")
  end
end
