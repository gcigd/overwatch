require "rails_helper"

RSpec.describe PublicationContactWarning do
  include ActiveSupport::Testing::TimeHelpers

  let(:publication) do
    Publication.new(author_id: 1, channel_id: 2, attempt_id: SecureRandom.uuid, title: "River level",
      description: "Contact (202) 555-0127.")
  end

  it "recognizes formatted phones and email addresses in either field" do
    expect(described_class.detected?(publication)).to be true

    publication.assign_attributes(title: "Contact <river+notes@example.test>.", description: "Water updates")
    expect(described_class.detected?(publication)).to be true

    publication.assign_attributes(title: "Record 2025550127", description: "@river_notes")
    expect(described_class.detected?(publication)).to be false
  end

  it "binds confirmation to the actor, attempt, channel and exact text until expiration" do
    issued_at = Time.current.change(usec: 0)
    token = travel_to(issued_at) { described_class.issue(publication) }
    expect(described_class.confirmed?(publication, token)).to be true

    { author_id: 3, channel_id: 5, attempt_id: SecureRandom.uuid, title: "Changed", description: "Other text" }.each do |field, value|
      edited = publication.dup
      edited[field] = value
      expect(described_class.confirmed?(edited, token)).to be false
    end

    travel_to issued_at + 10.minutes do
      expect(described_class.confirmed?(publication, token)).to be false
    end
  end
end
