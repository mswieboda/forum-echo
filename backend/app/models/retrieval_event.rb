class RetrievalEvent < ApplicationRecord
  belongs_to :chunk
  belongs_to :report

  validates :query, :rank, presence: true
end
