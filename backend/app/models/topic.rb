class Topic < ApplicationRecord
  has_many :posts
  has_many :chunks

  validates :title, :slug, :url, presence: true
end
