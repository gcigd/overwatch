class RegistrationPolicy
  def initialize(user, _record)
    @user = user
  end

  def new?
    Rails.configuration.x.lumetral.participation_open && @user.nil?
  end

  alias_method :create?, :new?
end
