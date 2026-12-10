require "rails_helper"

RSpec.describe "/api/ingest_runs", type: :request do
  let(:fields) { %w[id status started_at finished_at topics_seen posts_upserted chunks_embedded error_message] }

  describe "POST /api/ingest_runs" do
    it "creates a queued run and enqueues its ingest" do
      expect { post "/api/ingest_runs" }.to change(IngestRun, :count).by(1).and have_enqueued_job(IngestJob)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.keys).to match_array(fields)
      expect(response.parsed_body).to include("id" => IngestRun.last.id, "status" => "queued")
    end
  end

  describe "GET /api/ingest_runs/:id" do
    it "returns the run's status and counts" do
      run = IngestRun.create!(status: :succeeded, topics_seen: 5, posts_upserted: 12, chunks_embedded: 3)

      get "/api/ingest_runs/#{run.id}"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include("status" => "succeeded", "topics_seen" => 5, "posts_upserted" => 12,
                                              "chunks_embedded" => 3)
    end

    it "is not found for an unknown id" do
      get "/api/ingest_runs/0"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /api/ingest_runs/latest" do
    it "returns the newest run, whatever its status" do
      IngestRun.create!(status: :succeeded)
      running = IngestRun.create!(status: :running)

      get "/api/ingest_runs/latest"

      expect(response.parsed_body).to include("id" => running.id, "status" => "running")
    end

    it "returns null before the first ingest" do
      get "/api/ingest_runs/latest"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to be_nil
    end
  end
end
