require "rails_helper"

RSpec.describe Chunking::TokenEstimate do
  it "counts about 4 characters per token, rounding up" do
    expect(described_class.for("")).to eq(0)
    expect(described_class.for("abcd")).to eq(1)
    expect(described_class.for("abcde")).to eq(2)
    expect(described_class.for("a" * 1600)).to eq(400)
  end
end
