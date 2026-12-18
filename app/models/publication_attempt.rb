class PublicationAttempt < ApplicationRecord
  belongs_to :author, class_name: "User"

  self.filter_attributes += [:attempt_id]
end
