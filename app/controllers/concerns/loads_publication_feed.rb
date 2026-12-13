module LoadsPublicationFeed
  private

  def load_publication_feed(scope = Publication.all)
    @publications = policy_scope(scope).recent_first.includes(:author, :channel).load
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::StatementInvalid => error
    Rails.logger.warn("Publication feed unavailable (#{error.class})")
    response.status = :service_unavailable
  end
end
