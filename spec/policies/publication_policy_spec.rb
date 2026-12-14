require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe PublicationPolicy do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("policy_writer") }
  let(:outsider) { create_channel_user("policy_outsider") }
  let(:channel) { Channel.create!(owner: author, name: "River Watch", description: "Water updates", slug: "river-watch") }
  let(:attributes) { { channel:, title: "River level", description: "Water updates", attempt_id: SecureRandom.uuid } }

  it "allows only the signed-in author with current membership to publish locally" do
    publication = Publication.new(author:, **attributes)
    expect(described_class.new(author, publication)).to be_create
    expect(described_class.new(nil, publication)).not_to be_create
    expect(described_class.new(author, Publication.new(author: outsider, **attributes))).not_to be_create
    expect(described_class.new(outsider, Publication.new(author: outsider, **attributes))).not_to be_create

    channel.channel_memberships.find_by!(user: author).destroy!
    expect(described_class.new(author, publication)).not_to be_create
  end

  it "disables composition and publication when participation is closed" do
    publication = Publication.new(author:, **attributes)
    allow(Rails.configuration.x.lumetral).to receive(:participation_open).and_return(false)

    expect(described_class.new(author, Publication)).not_to be_new
    expect(described_class.new(author, publication)).not_to be_create
  end

  it "uses the same scope for guests and authors and excludes future records" do
    visible = Publication.create!(author:, **attributes)
    future = Publication.create!(author:, **attributes.merge(attempt_id: SecureRandom.uuid))
    available_at = 1.minute.from_now.change(usec: 0)
    Publication.where(id: future.id).update_all(published_at: available_at)

    [nil, author].each do |visitor|
      expect(described_class::Scope.new(visitor, Publication.all).resolve).to contain_exactly(visible)
    end

    travel_to available_at do
      expect(described_class::Scope.new(nil, Publication.all).resolve).to contain_exactly(visible, future)
    end
  end
end
