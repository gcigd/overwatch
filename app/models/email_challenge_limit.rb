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
    next_available_at(maximum, now, spacing:).nil?
  end

  def next_available_at(maximum, now, spacing: 0)
    window_reset = started_at + WINDOW if used >= maximum && !window_ended?(now)
    spacing_reset = last_used_at + spacing if spacing.positive? && last_used_at
    [window_reset, spacing_reset].compact.select { |deadline| deadline > now }.max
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
