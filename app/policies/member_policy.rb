class MemberPolicy
  def initialize(user, _record)
    @user = user
  end

  def show?
    Rails.configuration.x.lumetral.participation_open && @user.present?
  end
end
