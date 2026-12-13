class SessionPolicy
  def initialize(_user, _record)
  end

  def new?
    Rails.env.local?
  end

  alias_method :create?, :new?
  alias_method :resend?, :new?
  alias_method :verify?, :new?
  alias_method :destroy?, :new?
end
