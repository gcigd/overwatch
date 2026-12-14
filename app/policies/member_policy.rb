class MemberPolicy
  def initialize(user, _record)
    @user = user
  end

  def show?
    @user.present?
  end
end
