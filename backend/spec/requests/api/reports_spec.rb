require "rails_helper"

RSpec.describe "/api/reports", type: :request do
  let(:fields) do
    %w[id status window_from window_to llm_provider model no_rag_markdown rag_markdown error_message
       retry_after_seconds]
  end

  def create_report(**attributes)
    Report.create!(window_from: 7.days.ago, window_to: Time.current, **attributes)
  end

  describe "POST /api/reports" do
    it "creates a queued report for the last 7 days and enqueues its Generate" do
      expect { post "/api/reports" }.to change(Report, :count).by(1).and have_enqueued_job(GenerateReportJob)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.keys).to match_array(fields)
      expect(response.parsed_body).to include("id" => Report.last.id, "status" => "queued")
      expect(Report.last.window_from).to be_within(1.minute).of(7.days.ago)
    end
  end

  describe "GET /api/reports/:id" do
    it "returns the status and both Markdowns" do
      report = create_report(status: :rate_limited, no_rag_markdown: "# A", retry_after_seconds: 19,
                             error_message: "Groq free-tier limit hit, try again in 19 s")

      get "/api/reports/#{report.id}"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("status" => "rate_limited", "no_rag_markdown" => "# A",
                                              "rag_markdown" => nil, "retry_after_seconds" => 19,
                                              "error_message" => "Groq free-tier limit hit, try again in 19 s")
    end

    it "is not found for an unknown id" do
      get "/api/reports/0"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /api/reports/latest" do
    it "returns the newest succeeded report, skipping newer unfinished or failed ones" do
      succeeded = create_report(status: :succeeded, no_rag_markdown: "# A", rag_markdown: "# B")
      create_report(status: :rate_limited)
      create_report(status: :running)

      get "/api/reports/latest"

      expect(response.parsed_body).to include("id" => succeeded.id, "rag_markdown" => "# B")
    end

    it "returns null before the first successful Generate" do
      create_report(status: :failed)

      get "/api/reports/latest"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to be_nil
    end
  end
end
