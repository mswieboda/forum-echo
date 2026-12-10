require "rails_helper"

RSpec.describe IngestSchedule do
  include ActiveSupport::Testing::TimeHelpers

  it "is off until switched on" do
    expect(described_class.status).to eq(enabled: false, schedule: "every day at 12am CT (1am ET)", next_run_at: nil)
  end

  it "switches on as a dynamic Solid Queue task that runs IngestJob every day at midnight Chicago time" do
    travel_to Time.utc(2026, 12, 9, 22, 0) do
      described_class.enable!

      expect(SolidQueue::RecurringTask.dynamic.sole)
        .to have_attributes(key: "daily_ingest", class_name: "IngestJob", schedule: "0 0 * * * America/Chicago")
      expect(described_class.status).to include(enabled: true, next_run_at: Time.utc(2026, 12, 10, 6, 0))
    end
  end

  it "switches off by deleting the task" do
    described_class.enable!
    described_class.disable!

    expect(described_class.enabled?).to be(false)
    expect(SolidQueue::RecurringTask.count).to eq(0)
  end

  it "ignores a switch to the state it is already in" do
    2.times { described_class.enable! }
    expect(SolidQueue::RecurringTask.count).to eq(1)

    2.times { described_class.disable! }
    expect(SolidQueue::RecurringTask.count).to eq(0)
  end
end
