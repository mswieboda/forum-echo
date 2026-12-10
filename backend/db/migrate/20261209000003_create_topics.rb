class CreateTopics < ActiveRecord::Migration[8.1]
  def change
    # id is the Discourse topic id. created_at is the topic's creation time on Discourse, set on ingest.
    create_table :topics do |t|
      t.string :title, null: false
      t.string :slug, null: false
      t.string :category
      t.string :tags, array: true, null: false, default: []
      t.datetime :bumped_at
      t.integer :posts_count, null: false, default: 0
      t.string :url, null: false
      t.timestamps
    end
  end
end
