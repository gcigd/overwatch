class EmailChallengePolicy
  def initialize(_user, _record)
  end

  def create?
    Rails.env.local?
  end

  alias_method :verify?, :create?
end
