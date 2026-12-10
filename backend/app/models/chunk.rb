class Chunk < ApplicationRecord
  belongs_to :topic
  has_many :retrieval_events

  has_neighbors :embedding

  validates :header, :body_text, :token_estimate, :embedding, :first_posted_at, :last_posted_at, presence: true
  validates :content_hash, presence: true, uniqueness: true

  # A chunk is in the window if its newest post is.
  scope :in_window, ->(from = Ingestion.window_start) { where(last_posted_at: from..) }
end
