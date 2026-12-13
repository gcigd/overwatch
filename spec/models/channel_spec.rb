require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe Channel, type: :model do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:owner) { create_channel_user("channel_owner") }
  let(:attributes) { { owner:, name: "  River Watch ", description: " Local water news ", slug: "river-watch" } }

  it "creates the channel and its owner membership with a single save" do
    channel = described_class.create!(attributes)

    expect(channel).to have_attributes(owner:, name: "River Watch", description: "Local water news", slug: "river-watch")
    expect(channel.channel_memberships.sole.user).to eq(owner)
  end

  it "requires both text fields without imposing a numeric limit" do
    channel = described_class.new(attributes.merge(name: " ", description: "\n"))
    expect(channel).not_to be_valid
    expect(channel.errors).to be_of_kind(:name, :blank)
    expect(channel.errors).to be_of_kind(:description, :blank)

    channel.assign_attributes(name: "N" * 1024, description: "D" * 4096)
    expect(channel).to be_valid
  end

  it "accepts the slug boundaries and leaves new and create available" do
    channel = described_class.new(attributes)
    ["new", "create", "a-9", "a" * 48].each do |slug|
      channel.slug = slug
      expect(channel).to be_valid
    end
  end

  it "rejects invalid or overlength slugs without normalizing them" do
    channel = described_class.new(attributes)
    ["ab", "a" * 49, "1river", "River", "rivé", "river_watch", "river--watch", "river-", " river", "river\n"].each do |slug|
      channel.slug = slug
      expect(channel).not_to be_valid
      expect(channel.errors[:slug]).to be_present
    end
  end

  it "keeps the address and owner fixed and enforces slug uniqueness across owners" do
    channel = described_class.create!(attributes)
    other = create_channel_user("another_owner")
    duplicate = described_class.new(attributes.merge(owner: other))

    expect(duplicate).not_to be_valid
    expect(duplicate.errors).to be_of_kind(:slug, :taken)
    expect { channel.update!(slug: "another-river") }.to raise_error(ActiveRecord::ReadonlyAttributeError)
    expect { channel.update!(owner: other) }.to raise_error(ActiveRecord::ReadonlyAttributeError)
    expect(channel.reload).to have_attributes(slug: "river-watch", owner:)
  end

  it "rolls back a channel when its owner membership fails, leaving the slot available" do
    described_class.create!(attributes)
    candidate = described_class.new(attributes.merge(slug: "retry-river"))
    membership = candidate.channel_memberships.new(user: owner)
    allow(candidate.channel_memberships).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(membership))

    expect(candidate.save).to be(false)
    expect(candidate.errors).to be_of_kind(:base, :creation_failed)
    expect(described_class.exists?(slug: "retry-river")).to be(false)

    saved = described_class.create!(attributes.merge(slug: "retry-river"))
    expect(saved.channel_memberships.sole.user).to eq(owner)
  end

  it "uses a half-open UTC calendar month and a quota per owner" do
    Time.use_zone("America/Mexico_City") do
      travel_to(Time.utc(2026, 11, 30, 23, 59, 59)) do
        described_class.create!(attributes)
        described_class.create!(attributes.merge(slug: "second-river"))
        rejected = described_class.create(attributes.merge(slug: "third-river"))
        expect(rejected.errors).to be_of_kind(:base, :monthly_limit)

        other = create_channel_user("different_owner")
        expect(described_class.create!(attributes.merge(owner: other, slug: "other-river"))).to be_persisted
      end

      travel_to(Time.utc(2026, 12, 1)) do
        expect(Time.current.month).to eq(11)
        channel = described_class.create!(attributes.merge(slug: "third-river"))
        expect(channel.created_at.utc).to eq(Time.utc(2026, 12, 1))
      end
    end
  end

  context "with concurrent connections" do
    self.use_transactional_tests = false

    before do
      described_class.create!(attributes)
    end

    after do
      ChannelMembership.where(user: owner).delete_all
      described_class.where(owner:).delete_all
      owner.destroy!
    end

    it "serializes attempts for the final monthly slot" do
      workers = []
      ready = Queue.new
      owner_id = owner.id

      owner.with_lock do
        workers = %w[concurrent-one concurrent-two].map do |slug|
          Thread.new do
            described_class.with_connection do |connection|
              ready << Integer(connection.select_value("SELECT pg_backend_pid()"))
              described_class.create(attributes.merge(owner: User.find(owner_id), slug:))
            end
          end
        end

        Timeout.timeout(5) do
          pids = [ready.pop, ready.pop].join(", ")
          blocked_count = <<~SQL
            SELECT count(*) FROM pg_stat_activity
            WHERE pid IN (#{pids}) AND wait_event_type = 'Lock'
          SQL
          described_class.with_connection do |connection|
            sleep 0.01 until connection.select_value(blocked_count) == 2
          end
        end
      end

      saved, rejected = workers.map(&:value).partition(&:persisted?)
      expect(saved.size).to eq(1)
      expect(rejected.sole.errors).to be_of_kind(:base, :monthly_limit)
      expect(owner.owned_channels.count).to eq(2)
      expect(ChannelMembership.where(user: owner).count).to eq(2)
    ensure
      workers.each(&:join)
    end
  end
end
