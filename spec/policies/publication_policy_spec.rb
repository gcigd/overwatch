require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe PublicationPolicy do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("policy_writer") }
  let(:owner) { author }
  let(:outsider) { create_channel_user("policy_outsider") }
  let(:channel) { Channel.create!(owner:, name: "River Watch", description: "Water updates", slug: "river-watch") }
  let(:attributes) { { channel:, title: "River level", description: "Water updates", attempt_id: SecureRandom.uuid } }

  it "allows only the signed-in author with current membership to publish" do
    publication = Publication.new(author:, **attributes)
    expect(described_class.new(author, publication)).to be_create
    expect(described_class.new(nil, publication)).not_to be_create
    expect(described_class.new(author, Publication.new(author: outsider, **attributes))).not_to be_create
    expect(described_class.new(outsider, Publication.new(author: outsider, **attributes))).not_to be_create

    channel.channel_memberships.find_by!(user: author).destroy!
    expect(described_class.new(author, publication)).not_to be_create
  end

  context "when a member publishes in someone else's channel" do
    let(:owner) { create_channel_user("policy_owner") }
    let!(:membership) { channel.channel_memberships.create!(user: author) }
    let!(:publication) { Publication.create!(author:, **attributes) }

    it "allows the author to edit, update and delete even after leaving the channel" do
      membership.destroy!

      expect(Pundit.policy!(author, publication)).to have_attributes(edit?: true, update?: true, destroy?: true)
    end

    it "allows the channel owner to manage only their own publication" do
      own = Publication.create!(author: owner, **attributes.merge(attempt_id: SecureRandom.uuid))

      expect(Pundit.policy!(owner, own)).to have_attributes(edit?: true, update?: true, destroy?: true)
      expect(Pundit.policy!(owner, publication)).to have_attributes(edit?: false, update?: false, destroy?: false)
    end

    it "keeps public reads open without granting author permissions to other readers" do
      member = create_channel_user("policy_member")
      channel.channel_memberships.create!(user: member)

      [owner, member, outsider, nil].each do |reader|
        expect(Pundit.policy!(reader, publication)).to have_attributes(edit?: false, update?: false, destroy?: false)
        expect(Pundit.policy_scope!(reader, Publication)).to contain_exactly(publication)
      end
    end

    it "stops granting author permissions as soon as the session expires" do
      freeze_time do
        token = Session.issue!(author)
        user = Session.resume(token).user
        expect(Pundit.policy!(user, publication)).to have_attributes(edit?: true, update?: true, destroy?: true)

        travel Session::LIFETIME
        expired_user = Session.resume(token)&.user
        expect(Pundit.policy!(expired_user, publication)).to have_attributes(edit?: false, update?: false, destroy?: false)
      end
    end
  end

  it "does not grant author actions on an unsaved publication" do
    draft = Publication.new(author:, **attributes)
    expect(Pundit.policy!(author, draft)).to have_attributes(edit?: false, update?: false, destroy?: false)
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
