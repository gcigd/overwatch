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

  it "versions real edits and keeps the original publication and retry metadata" do
    publication.save!
    publication.reload
    original = publication.attributes.slice("id", "author_id", "channel_id", "published_at", "attempt_id", "content_digest")
    expect(publication).to have_attributes(lock_version: 0, edited_at: nil)

    travel 1.minute do
      publication.update!(title: "River update")
      expect(publication.reload).to have_attributes(lock_version: 1, edited_at: Time.current)
    end

    travel 2.minutes do
      publication.update!(description: "The river is falling.")
      expect(publication.reload).to have_attributes(lock_version: 2, edited_at: Time.current)
      expect(publication.attributes).to include(original)
    end
  end

  it "does not mark equivalent or invalid text as an edit" do
    publication.description = "Line one\nLine two"
    publication.save!
    publication.update!(description: "Line one\r\nLine two")
    expect(publication.reload).to have_attributes(lock_version: 0, edited_at: nil)

    publication.update!(title: "Level update")
    edited_at = publication.reload.edited_at
    travel 1.minute do
      publication.update!(title: "Level update")
      expect(publication.update(description: " ")).to be(false)
      expect(publication.reload).to have_attributes(lock_version: 1, edited_at:)
    end
  end

  it "rejects stale saves and deletes, including a late edit after deletion" do
    publication.save!
    stale_edit = described_class.find(publication.id)
    stale_delete = described_class.find(publication.id)
    publication.update!(title: "Latest reading")

    expect { stale_edit.update!(title: "Earlier reading") }.to raise_error(ActiveRecord::StaleObjectError)
    expect { stale_delete.destroy! }.to raise_error(ActiveRecord::StaleObjectError)
    expect(publication.reload.title).to eq("Latest reading")

    late_edit = described_class.find(publication.id)
    publication.destroy!
    expect { late_edit.update!(description: "Late update") }.to raise_error(ActiveRecord::StaleObjectError)
    expect(described_class.exists?(publication.id)).to be(false)
  end

  it "keeps only the author and attempt keys after deletion and prevents reuse" do
    publication.save!
    publication.destroy!

    expect(PublicationAttempt.sole.attributes).to eq("author_id" => author.id, "attempt_id" => attempt_id)
    expect do
      described_class.transaction(requires_new: true) do
        described_class.create!(author:, channel:, attempt_id:, title: "Retry", description: "New text")
      end
    end.to raise_error(ActiveRecord::RecordNotUnique)
    expect(described_class.count).to eq(0)
  end

  it "releases the attempt when creation rolls back" do
    draft = publication
    described_class.transaction(requires_new: true) do
      draft.save!
      raise ActiveRecord::Rollback
    end

    expect(PublicationAttempt.count).to eq(0)
    expect { draft.save! }.to change(PublicationAttempt, :count).by(1)
  end
end
