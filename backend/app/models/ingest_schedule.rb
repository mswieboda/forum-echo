# The daily ingest (D14). It is a Solid Queue dynamic recurring task, so "on" means its row exists in
# solid_queue_recurring_tasks and "off" means it doesn't: off until switched on, and the choice survives restarts.
# The scheduler inside Puma polls for the row, so switching needs no restart.
class IngestSchedule
  KEY = "daily_ingest".freeze
  # Midnight in Chicago is 1am in New York all year: both switch to daylight saving time on the same dates.
  SCHEDULE = "0 0 * * * America/Chicago".freeze
  DESCRIPTION = "every day at 12am CT (1am ET)".freeze

  class << self
    def status
      { enabled: enabled?, schedule: DESCRIPTION, next_run_at: task&.next_time }
    end

    # Both switches are no-ops when already in that state, so repeated requests are safe. Two requests racing within
    # the same instant could still both pass the check; that's accepted for a local, single-user toggle.
    def enable!
      return if enabled?

      SolidQueue.schedule_recurring_task(KEY, class: "IngestJob", schedule: SCHEDULE, description: "Daily forum ingest")
    end

    def disable!
      SolidQueue.unschedule_recurring_task(KEY) if enabled?
    end

    def enabled?
      task.present?
    end

    private

    def task
      SolidQueue::RecurringTask.dynamic.find_by(key: KEY)
    end
  end
end
