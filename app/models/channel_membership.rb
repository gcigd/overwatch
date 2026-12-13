class ChannelMembership < ApplicationRecord
  belongs_to :channel, inverse_of: :channel_memberships
  belongs_to :user
end
