require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe ChannelPolicy do
  include ChannelUsers

  let(:owner) { create_channel_user("policy_owner") }
  let(:channel) { Channel.new(owner:) }

  it "allows the account to open and submit its own creation form" do
    policy = described_class.new(owner, channel)
    expect(policy.new?).to be(true)
    expect(policy.create?).to be(true)
  end

  it "rejects guests, unsaved users and different owners" do
    [nil, User.new, create_channel_user("other_owner")].each do |actor|
      policy = described_class.new(actor, channel)
      expect(policy.new?).to be(false)
      expect(policy.create?).to be(false)
    end
  end

  it "keeps channel creation behind the participation gate" do
    allow(Rails.configuration.x.lumetral).to receive(:participation_open).and_return(false)
    expect(described_class.new(owner, channel).create?).to be(false)
  end

  context "with an open channel" do
    let(:channel) { Channel.create!(owner:, name: "River Watch", description: "Water news", slug: "river-watch") }

    it "allows guests and members to browse public channels" do
      [nil, owner].each do |actor|
        expect(described_class.new(actor, channel).show?).to be(true)
        expect(described_class::Scope.new(actor, Channel).resolve).to contain_exactly(channel)
      end
    end

    it "permits current accounts to join directly, including an existing member retrying" do
      reader = create_channel_user("policy_reader")
      expect(described_class.new(reader, channel).join?).to be(true)
      expect(described_class.new(owner, channel).join?).to be(true)
    end

    it "requires an existing account and channel for a join" do
      expect(described_class.new(nil, channel).join?).to be(false)
      expect(described_class.new(User.new, channel).join?).to be(false)
      expect(described_class.new(owner, Channel.new).join?).to be(false)
    end

    it "keeps joins behind the access gate while leaving reads public" do
      allow(Rails.configuration.x.lumetral).to receive(:participation_open).and_return(false)
      policy = described_class.new(owner, channel)
      expect(policy.join?).to be(false)
      expect(policy.show?).to be(true)
    end
  end
end
