module Api
  class IngestSchedulesController < ApplicationController
    def show
      render json: IngestSchedule.status
    end

    # PUT /api/ingest_schedule {"enabled": true|false}. A missing "enabled" is a 400.
    def update
      if ActiveModel::Type::Boolean.new.cast(params.fetch(:enabled))
        IngestSchedule.enable!
      else
        IngestSchedule.disable!
      end
      render json: IngestSchedule.status
    end
  end
end
