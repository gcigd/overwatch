module ChannelUsers
  def create_channel_user(username)
    now = Time.current
    email = "#{username}@example.test"
    user = User.new(email:, email_key: Digest::SHA256.hexdigest(email), username:, age_confirmed_at: now)
    LegalAcceptance::CURRENT_VERSIONS.each do |document, version|
      user.legal_acceptances.build(document:, version:, accepted_at: now)
    end
    user.save!
    user
  end
end
