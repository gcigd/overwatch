class MemberPolicy
  def initialize(user, _record)
    @user = user
  end

  def show?
    Rails.env.local? && @user.present?
  end
end
