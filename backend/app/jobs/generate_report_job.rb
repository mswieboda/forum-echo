# Runs one Generate (A, then B) and records its progress and outcome on the Report, which the UI polls.
class GenerateReportJob < ApplicationJob
  def perform(report)
    report.update!(status: :running)
    Generation::ReportGenerator.new.call(report)
    report.update!(status: :succeeded)
  rescue Llm::RateLimitedError => error
    report.update!(status: :rate_limited, retry_after_seconds: error.retry_after, error_message: error.message)
  rescue StandardError => error
    Rails.logger.error("GenerateReportJob failed: #{error.class}: #{error.message}")
    report.update!(status: :failed, error_message: "#{error.class}: #{error.message}")
  end
end
