module Ingestion
  # The window rule (E2): a post is "recent" if it was created on or after this time.
  def self.window_start(days: ENV.fetch("INGEST_WINDOW_DAYS", "7").to_i)
    days.days.ago
  end
end
