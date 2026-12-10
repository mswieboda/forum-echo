require "rails_helper"

RSpec.describe GenerateReportJob do
  let(:report) { Report.create!(window_from: 7.days.ago, window_to: Time.current) }
  let(:generator) { instance_double(Generation::ReportGenerator) }

  before { allow(Generation::ReportGenerator).to receive(:new).and_return(generator) }

  it "marks the report running, then succeeded" do
    allow(generator).to receive(:call) { |running_report| expect(running_report).to be_running }

    described_class.perform_now(report)

    expect(report.reload).to be_succeeded
  end

  it "records a rate limit with Groq's retry-after" do
    allow(generator).to receive(:call).and_raise(Llm::RateLimitedError.new(retry_after: 12))

    described_class.perform_now(report)

    expect(report.reload).to have_attributes(status: "rate_limited", retry_after_seconds: 12,
                                             error_message: "Groq free-tier limit hit, try again in 12 s")
  end

  it "records a failure with the error" do
    allow(generator).to receive(:call).and_raise(Faraday::UnauthorizedError, "the server responded with status 401")

    described_class.perform_now(report)

    expect(report.reload).to have_attributes(status: "failed",
                                             error_message: "Faraday::UnauthorizedError: the server responded with status 401")
  end
end
