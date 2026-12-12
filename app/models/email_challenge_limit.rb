class EmailChallengeLimit < ApplicationRecord
  WINDOW = 15.minutes

  def self.with_bucket(operation, subject_key)
    transaction do
      bucket = find_or_create_by!(operation:, subject_key:)
      bucket.with_lock { yield bucket }
    end
  end

  def available?(maximum, now, spacing: 0)
    update!(started_at: now, used: 0) if window_ended?(now)
    return false if spacing.positive? && last_used_at && now < last_used_at + spacing

    used < maximum
  end

  def consume!(now)
    if window_ended?(now)
      update!(started_at: now, last_used_at: now, used: 1)
    else
      update!(last_used_at: now, used: used + 1)
    end
  end

  private

  def window_ended?(now)
    started_at.nil? || now >= started_at + WINDOW
  end
end
