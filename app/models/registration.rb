class Registration
  include ActiveModel::Model

  attr_accessor :username, :age_confirmation, :agreement, :terms, :privacy

  validates :age_confirmation, :agreement, acceptance: { accept: "yes", allow_nil: false }
  validate :accepted_current_versions

  def save(challenge)
    return unless valid?

    now = Time.current
    user = User.new(email: challenge.email, email_key: challenge.email_key, username:, age_confirmed_at: now)
    submitted_versions.each do |document, version|
      user.legal_acceptances.build(document:, version:, accepted_at: now)
    end

    return user if user.save

    errors.merge!(user.errors)
    nil
  end

  private

  def submitted_versions
    { "terms" => terms, "privacy" => privacy }
  end

  def accepted_current_versions
    errors.add(:base, :legal_versions) unless submitted_versions == LegalAcceptance::CURRENT_VERSIONS
  end
end
