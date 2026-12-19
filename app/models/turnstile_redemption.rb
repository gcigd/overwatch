class TurnstileRedemption < ApplicationRecord
  self.filter_attributes += [:token_digest]

  # Siteverify's replay detection is eventually consistent. Claim each success
  # atomically across Rails processes for the token's full five-minute lifetime.
  def self.claim(token)
    where(created_at: ...5.minutes.ago).delete_all
    insert({ token_digest: Digest::SHA256.hexdigest(token) }).any?
  end
end
