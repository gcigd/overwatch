class PublicationPolicy
  class Scope
    def initialize(_user, scope)
      @scope = scope
    end

    def resolve
      @scope.where(published_at: ..Time.current)
    end
  end

  def initialize(user, publication)
    @user = user
    @publication = publication
  end

  def new?
    Rails.configuration.x.lumetral.participation_open && @user&.persisted? == true
  end

  def create?
    new? && @publication.author == @user &&
      @user.channel_memberships.exists?(channel_id: @publication.channel_id)
  end
end
