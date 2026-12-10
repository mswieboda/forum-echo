class CreateReports < ActiveRecord::Migration[8.1]
  def change
    # One row holds both variants: A (no RAG) and B (RAG).
    create_table :reports do |t|
      t.string :status, null: false, default: "queued"
      t.datetime :window_from, null: false
      t.datetime :window_to, null: false
      t.string :llm_provider
      t.string :model
      t.text :no_rag_markdown
      t.text :rag_markdown
      t.text :error_message
      t.integer :retry_after_seconds
      t.timestamps
    end
  end
end
