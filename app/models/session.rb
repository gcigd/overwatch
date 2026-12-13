class Session < ApplicationRecord
  LIFETIME = 30.days

  belongs_to :user

  def self.issue!(user)
    token = SecureRandom.urlsafe_base64(32)
    create!(user:, token_key: Digest::SHA256.hexdigest(token), expires_at: LIFETIME.from_now)
    token
  end

  def self.resume(token)
    return unless token.is_a?(String)

    where("expires_at > ?", Time.current).find_by(token_key: Digest::SHA256.hexdigest(token))
  end
end
