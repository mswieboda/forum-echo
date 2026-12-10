require "rails_helper"

RSpec.describe Report do
  it "requires the window it covers" do
    report = described_class.new

    expect(report).not_to be_valid
    expect(report.errors.attribute_names).to include(:window_from, :window_to)
  end

  it "accepts rate_limited as a status" do
    expect(described_class.new(status: "rate_limited", window_from: 7.days.ago, window_to: Time.current)).to be_valid
  end
end
