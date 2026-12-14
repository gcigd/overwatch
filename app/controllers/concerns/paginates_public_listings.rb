module PaginatesPublicListings
  PAGE_SIZE = 25

  private

  def read_listing_cursor
    @listing_cursor = params[:after]
    return if @listing_cursor.nil? || (@listing_cursor.is_a?(String) && @listing_cursor.bytesize <= 1024)

    raise ActionController::BadRequest, "Invalid listing cursor"
  end

  def paginate_public_listing(scope, purpose:, timestamp:)
    verifier = Rails.application.message_verifier(:public_listing_cursor)
    if @listing_cursor
      position = verifier.verified(@listing_cursor, purpose:)
      raise ActionController::BadRequest, "Invalid listing cursor" unless position

      scope = scope.before_cursor(*position)
    end

    records = scope.limit(PAGE_SIZE + 1).to_a
    if records.size > PAGE_SIZE
      records.pop
      last = records.last
      @next_listing_cursor = verifier.generate([last.public_send(timestamp).utc.iso8601(6), last.id], purpose:)
    end
    records
  end
end
