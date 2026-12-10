require "rails_helper"

RSpec.describe "/api/ingest_schedule", type: :request do
  describe "GET /api/ingest_schedule" do
    it "is off by default, with when it would run" do
      get "/api/ingest_schedule"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq("enabled" => false, "schedule" => "every day at 12am CT (1am ET)", "next_run_at" => nil)
    end
  end

  describe "PUT /api/ingest_schedule" do
    it "switches the daily ingest on and returns its next run" do
      put "/api/ingest_schedule", params: { enabled: true }, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("enabled" => true, "next_run_at" => be_present)
      expect(IngestSchedule.enabled?).to be(true)
    end

    it "switches it off again" do
      IngestSchedule.enable!

      put "/api/ingest_schedule", params: { enabled: false }, as: :json

      expect(response.parsed_body).to include("enabled" => false, "next_run_at" => nil)
      expect(IngestSchedule.enabled?).to be(false)
    end

    it "is a bad request without enabled" do
      put "/api/ingest_schedule", params: {}, as: :json

      expect(response).to have_http_status(:bad_request)
    end
  end
end
