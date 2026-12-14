class SessionPolicy
  def initialize(_user, _record)
  end

  def new?
    Rails.configuration.x.lumetral.participation_open
  end

  alias_method :create?, :new?
  alias_method :resend?, :new?
  alias_method :verify?, :new?

  def destroy?
    Rails.env.local? || Rails.env.production?
  end
end
