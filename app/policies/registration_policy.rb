class RegistrationPolicy
  def initialize(user, _record)
    @user = user
  end

  def new?
    Rails.env.local? && @user.nil?
  end

  alias_method :create?, :new?
end
