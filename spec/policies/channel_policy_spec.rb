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

  it "keeps channel creation behind the local access gate" do
    allow(Rails.env).to receive(:local?).and_return(false)
    expect(described_class.new(owner, channel).create?).to be(false)
  end
end
