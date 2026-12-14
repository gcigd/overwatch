class RegistrationPolicy
  def initialize(user, _record)
    @user = user
  end

  def new?
    @user.nil?
  end

  alias_method :create?, :new?
end
