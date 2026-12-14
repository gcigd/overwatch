class User < ApplicationRecord
  USERNAME_FORMAT = /\A[a-z][a-z0-9_]{2,23}\z/
  RESERVED_USERNAMES = %w[overwatch admin administrator support security moderator system].freeze

  encrypts :email
  attr_readonly :email, :email_key, :username, :age_confirmed_at

  has_many :legal_acceptances, dependent: :destroy
  has_many :sessions, dependent: :destroy
  has_many :channel_memberships
  has_many :channels, through: :channel_memberships
  has_many :publications, foreign_key: :author_id, inverse_of: :author
  has_many :owned_channels, class_name: "Channel", foreign_key: :owner_id, inverse_of: :owner

  validates :email, :email_key, :age_confirmed_at, presence: true
  validates :username, format: { with: USERNAME_FORMAT }, exclusion: { in: RESERVED_USERNAMES }, uniqueness: true
  validate :accepted_current_documents, on: :create

  private

  def accepted_current_documents
    expected = LegalDocument.current_versions
    submitted = legal_acceptances.to_h { |acceptance| [ acceptance.document, acceptance.version ] }

    unless expected.any? && legal_acceptances.size == expected.size && submitted == expected
      errors.add(:base, :legal_versions)
    end
  end
end
