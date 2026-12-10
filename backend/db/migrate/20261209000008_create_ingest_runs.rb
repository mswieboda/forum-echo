class CreateIngestRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :ingest_runs do |t|
      t.string :status, null: false, default: "queued"
      t.datetime :started_at
      t.datetime :finished_at
      t.integer :topics_seen, null: false, default: 0
      t.integer :posts_upserted, null: false, default: 0
      t.integer :chunks_embedded, null: false, default: 0
      t.text :error_message
      t.timestamps
    end
  end
end
