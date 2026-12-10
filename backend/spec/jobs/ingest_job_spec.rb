require "rails_helper"

RSpec.describe IngestJob do
  let(:run) { IngestRun.create! }
  let(:ingest) { instance_double(Ingestion::IngestWindow) }

  before { allow(Ingestion::IngestWindow).to receive(:new).and_return(ingest) }

  it "records a successful run with its counts" do
    allow(ingest).to receive(:call).and_return(topics_seen: 3, posts_upserted: 12, chunks_embedded: 5)

    described_class.perform_now(run)

    expect(run.reload).to have_attributes(status: "succeeded", topics_seen: 3, posts_upserted: 12, chunks_embedded: 5,
                                          started_at: be_present, finished_at: be_present)
  end

  it "creates its own run when the daily schedule enqueues it without one" do
    allow(ingest).to receive(:call).and_return(topics_seen: 1, posts_upserted: 0, chunks_embedded: 0)

    expect { described_class.perform_now }.to change(IngestRun, :count).by(1)
    expect(IngestRun.last).to have_attributes(status: "succeeded", topics_seen: 1)
  end

  it "records a failed run with the error" do
    allow(ingest).to receive(:call).and_raise(Faraday::ServerError, "the server responded with status 503")

    described_class.perform_now(run)

    expect(run.reload).to have_attributes(status: "failed", finished_at: be_present,
                                          error_message: "Faraday::ServerError: the server responded with status 503")
  end
end
