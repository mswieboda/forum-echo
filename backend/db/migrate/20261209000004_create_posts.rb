class CreatePosts < ActiveRecord::Migration[8.1]
  def change
    # id is the Discourse post id.
    create_table :posts do |t|
      t.references :topic, null: false, foreign_key: true
      t.integer :post_number, null: false
      t.integer :reply_to_post_number
      t.string :author, null: false
      t.datetime :posted_at, null: false
      t.text :body_text, null: false
      t.integer :like_count, null: false, default: 0
      t.boolean :context_only, null: false, default: false
      t.string :content_hash, null: false
      t.timestamps
    end
    add_index :posts, [ :topic_id, :post_number ], unique: true
  end
end
