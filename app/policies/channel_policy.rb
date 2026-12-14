class ChannelPolicy
  class Scope
    def initialize(_user, scope)
      @scope = scope
    end

    def resolve
      @scope.all
    end
  end

  def initialize(user, channel)
    @user = user
    @channel = channel
  end

  def create?
    Rails.configuration.x.lumetral.participation_open && @user.present? && @user.persisted? && @channel.owner == @user
  end

  alias_method :new?, :create?

  def show?
    @channel.persisted?
  end

  def join?
    Rails.configuration.x.lumetral.participation_open && @user&.persisted? == true && show?
  end
end
