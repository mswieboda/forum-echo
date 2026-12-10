class Post < ApplicationRecord
  belongs_to :topic

  validates :post_number, :author, :posted_at, :body_text, :content_hash, presence: true
end
