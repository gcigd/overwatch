class ChannelPolicy
  def initialize(user, channel)
    @user = user
    @channel = channel
  end

  def create?
    Rails.env.local? && @user.present? && @user.persisted? && @channel.owner == @user
  end

  alias_method :new?, :create?
end
