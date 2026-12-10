class IngestRun < ApplicationRecord
  enum :status, %w[queued running succeeded failed].index_by(&:itself), validate: true
end
