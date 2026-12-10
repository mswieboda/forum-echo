require "rails_helper"

RSpec.describe "/api/chunks", type: :request do
  let(:topic) { Topic.create!(title: "Crystal 1.15", slug: "crystal-1-15", url: "https://forum.test/t/crystal-1-15/1") }
  let(:report) { Report.create!(window_from: 7.days.ago, window_to: Time.current) }

  def create_chunk(name, retrieval_count:)
    topic.chunks.create!(header: "[Topic: #{name}]", body_text: "Post #1 by ann:\n#{name}", token_estimate: 10,
                         content_hash: name, embedding: Array.new(384, 0.1), first_posted_at: 1.day.ago,
                         last_posted_at: 1.day.ago, retrieval_count: retrieval_count)
  end

  describe "GET /api/chunks/top" do
    it "lists retrieved chunks, most retrieved first, with their topic and a snippet" do
      create_chunk("never", retrieval_count: 0)
      three = create_chunk("three", retrieval_count: 3)
      five = create_chunk("five", retrieval_count: 5)

      get "/api/chunks/top"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.map { |row| row["id"] }).to eq([ five.id, three.id ])
      expect(response.parsed_body.first).to eq(
        "id" => five.id, "retrieval_count" => 5, "topic_title" => "Crystal 1.15",
        "topic_url" => "https://forum.test/t/crystal-1-15/1", "snippet" => "Post #1 by ann: five",
        "used_by_report" => false
      )
    end

    it "marks the chunks the given report used" do
      used = create_chunk("used", retrieval_count: 2)
      create_chunk("other", retrieval_count: 1)
      report.retrieval_events.create!(chunk: used, query: "coverage", rank: 1)

      get "/api/chunks/top", params: { report_id: report.id }

      expect(response.parsed_body.map { |row| row["used_by_report"] }).to eq([ true, false ])
    end

    it "honours limit, clamped to 1..100" do
      3.times { |i| create_chunk("chunk #{i}", retrieval_count: 1) }

      get "/api/chunks/top", params: { limit: 2 }
      expect(response.parsed_body.size).to eq(2)

      get "/api/chunks/top", params: { limit: 0 }
      expect(response.parsed_body.size).to eq(1)
    end

    it "returns an empty list before any retrieval" do
      get "/api/chunks/top"

      expect(response.parsed_body).to eq([])
    end
  end
end
