class CreateChunks < ActiveRecord::Migration[8.1]
  def change
    create_table :chunks do |t|
      t.references :topic, null: false, foreign_key: true
      t.integer :post_numbers, array: true, null: false, default: []
      t.text :header, null: false
      t.text :body_text, null: false
      t.integer :token_estimate, null: false
      t.string :content_hash, null: false, index: { unique: true }
      t.vector :embedding, limit: 384, null: false
      t.float :x
      t.float :y
      t.datetime :first_posted_at, null: false
      t.datetime :last_posted_at, null: false
      t.integer :retrieval_count, null: false, default: 0
      t.timestamps
    end
    add_index :chunks, :embedding, using: :hnsw, opclass: :vector_cosine_ops
  end
end
