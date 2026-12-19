class PublicationEditAttempt < ApplicationRecord
  belongs_to :publication

  self.filter_attributes += [:attempt_id, :content_digest]
end
