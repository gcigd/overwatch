require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe Publication do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("publication_writer") }
  let(:channel) { Channel.create!(owner: author, name: "River Watch", description: "Water updates", slug: "river-watch") }
  let(:attempt_id) { SecureRandom.uuid }
  let(:publication) { described_class.new(author:, channel:, attempt_id:, title: "River level", description: "The river is rising.") }

  it "accepts the exact Unicode limits and rejects one character more" do
    publication.title = "🏞" * described_class::TITLE_LIMIT
    publication.description = "á" * described_class::DESCRIPTION_LIMIT
    expect(publication).to be_valid

    publication.title += "!"
    publication.description += "!"
    expect(publication).not_to be_valid
    expect(publication.errors.details.values.flatten.map { |error| error[:error] }).to eq([:too_long, :too_long])
  end

  it "requires nonblank text, a valid attempt and text the database can store" do
    publication.assign_attributes(attempt_id: "invalid", title: " \n", description: "Invalid\0text")

    expect(publication).not_to be_valid
    expect(publication.errors.details).to include(:attempt_id, :title, :description)
  end

  it "assigns its date and original composition digest on insert" do
    travel_to Time.utc(2026, 12, 13, 10) do
      publication.published_at = 1.day.from_now
      publication.content_digest = "supplied"
      publication.save!
      expect(publication.reload.published_at).to eq(Time.current)
      expect(publication.content_digest).to eq(publication.composition_digest)
    end
  end

  it "enforces a single committed publication per author and attempt" do
    publication.save!
    expect do
      described_class.transaction(requires_new: true) do
        described_class.create!(author:, channel:, attempt_id:, title: "New", description: "Different text")
      end
    end.to raise_error(ActiveRecord::RecordNotUnique)
  end
end
