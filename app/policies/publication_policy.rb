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
    @user&.persisted? == true
  end

  def create?
    new? && @publication.author == @user &&
      @user.channel_memberships.exists?(channel_id: @publication.channel_id)
  end

  def update?
    @user&.persisted? == true && @publication.persisted? && @publication.author_id == @user.id
  end

  alias_method :edit?, :update?
  alias_method :destroy?, :update?
end
