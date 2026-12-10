module Api
  class HealthController < ApplicationController
    def show
      render json: {
        db: database_up?,
        embedder: Embeddings::Client.new.healthy?,
        llm_provider: Llm.provider
      }
    end

    private

    def database_up?
      ActiveRecord::Base.with_connection { |connection| connection.select_value("SELECT 1") == 1 }
    rescue ActiveRecord::ActiveRecordError
      false
    end
  end
end
