module LoadsPublicationFeed
  include PaginatesPublicListings

  private

  def load_publication_feed(channel: nil)
    scope = channel ? Publication.where(channel:) : Publication.all
    purpose = channel ? "channel_feed:#{channel.id}" : "public_feed"
    feed = policy_scope(scope).recent_first.includes(:author, :channel)
    @publications = paginate_public_listing(feed, purpose:, timestamp: :published_at)
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::StatementInvalid => error
    skip_policy_scope
    report_public_read_failure(error)
  end
end
