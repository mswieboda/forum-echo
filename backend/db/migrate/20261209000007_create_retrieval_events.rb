class CreateRetrievalEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :retrieval_events do |t|
      # Deleting a chunk (E3 re-chunking) deletes its retrieval stats too.
      t.references :chunk, null: false, foreign_key: { on_delete: :cascade }
      t.references :report, null: false, foreign_key: true
      t.string :query, null: false
      t.integer :rank, null: false
      t.float :distance # null for coverage-guard picks (D12)
      t.datetime :created_at, null: false
    end
  end
end
