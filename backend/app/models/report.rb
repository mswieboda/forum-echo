class Report < ApplicationRecord
  has_many :retrieval_events

  enum :status, %w[queued running succeeded rate_limited failed].index_by(&:itself), validate: true

  validates :window_from, :window_to, presence: true
end
