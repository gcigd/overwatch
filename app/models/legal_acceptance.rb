class LegalAcceptance < ApplicationRecord
  belongs_to :user

  attr_readonly :user_id, :document, :version, :accepted_at

  validates :document, inclusion: { in: %w[terms privacy] }
  validates :version, :accepted_at, presence: true
end
