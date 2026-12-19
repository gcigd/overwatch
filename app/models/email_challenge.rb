class EmailChallenge < ApplicationRecord
  LIFETIME = 10.minutes
  RESEND_SPACING = 60.seconds
  SEND_LIMIT = 3
  FAILURE_LIMIT = 5
  IP_SEND_LIMIT = 20
  IP_VERIFY_LIMIT = 100
  LOCAL_LIMIT_SUBJECT = "local"
  TOKEN_FORMAT = /\A[A-Za-z0-9_-]{43}\z/
  OTP_FORMAT = /\A[0-9]{6}\z/

  encrypts :email
  scope :pending, -> { where(verified_at: nil) }
  scope :verified, -> { where.not(verified_at: nil) }

  generates_token_for :verified_access, expires_in: LIFETIME do
    verified_at
  end

  class << self
    def request_code(address, client_address: nil, turnstile_token: nil, resend: false)
      network_quota_expires_at = consume_network_attempt("ip_send", IP_SEND_LIMIT, client_address)
      return { quota_expires_at: network_quota_expires_at } if network_quota_expires_at

      email = normalize_email(address)
      return :invalid unless email

      check = Turnstile.verify(turnstile_token, operation: resend ? :resend : :send)
      return :turnstile_rejected if check == :rejected
      return :turnstile_unavailable unless check == :approved

      email_key = digest("email", email)
      with_email_limits(email_key) do |sends, failures|
        now = Time.current
        failure_quota_expires_at = failures.next_available_at(FAILURE_LIMIT, now) unless failures.available?(FAILURE_LIMIT, now)
        send_quota_expires_at = sends.next_available_at(SEND_LIMIT, now)
        quota_expires_at = [failure_quota_expires_at, send_quota_expires_at].compact.max
        next { quota_expires_at: } if quota_expires_at
        next :limited unless sends.available?(SEND_LIMIT, now, spacing: RESEND_SPACING)

        sends.consume!(now)
        token = SecureRandom.urlsafe_base64(32)
        challenge_key = digest("challenge", token)
        otp = format("%06d", SecureRandom.random_number(1_000_000))
        next :unavailable unless deliver_code(email, otp)

        pending.where(email_key:).delete_all
        create!(email:, email_key:, challenge_key:, otp_key: digest(challenge_key, otp), expires_at: now + LIFETIME)
        token
      end
    end

    def verify_code(token, otp, client_address: nil)
      return :limited if consume_network_attempt("ip_verify", IP_VERIFY_LIMIT, client_address)
      challenge = pending_challenge(token)
      return :invalid unless challenge

      with_email_limits(challenge.email_key) do |_sends, failures|
        now = Time.current
        challenge = pending.find_by(id: challenge.id)
        next :invalid unless challenge && now < challenge.expires_at
        next :limited unless failures.available?(FAILURE_LIMIT, now)

        if matches_code?(challenge, otp)
          challenge.update!(verified_at: now, otp_key: nil)
          challenge.generate_token_for(:verified_access)
        else
          failures.consume!(now)
          next :invalid if failures.available?(FAILURE_LIMIT, now)

          pending.where(email_key: challenge.email_key).delete_all
          :limited
        end
      end
    end

    def pending_email(token)
      pending_challenge(token)&.email
    end

    def verified_email(verification_token)
      verified_access(verification_token)&.email
    end

    def verified_access(verification_token)
      return unless verification_token.is_a?(String)

      verified.find_by_token_for(:verified_access, verification_token)
    end

    # The proof remains available after a rejected write. A successful write
    # consumes it in the same transaction as the account or session.
    def redeem(verification_token)
      return unless verification_token.is_a?(String)

      transaction(requires_new: true) do
        challenge = verified.lock.find_by_token_for(:verified_access, verification_token)
        next unless challenge && challenge.verified_at + LIFETIME > Time.current

        result = yield challenge
        challenge.destroy! if result
        result
      end
    end

    private

    def pending_challenge(token)
      return unless token.is_a?(String) && TOKEN_FORMAT.match?(token)

      pending.find_by(challenge_key: digest("challenge", token))
    end

    # Return the quota expiry when the attempt is blocked.
    def consume_network_attempt(operation, maximum, client_address)
      EmailChallengeLimit.with_bucket(operation, network_subject(client_address)) do |bucket|
        now = Time.current
        next bucket.next_available_at(maximum, now) unless bucket.available?(maximum, now)

        bucket.consume!(now)
        nil
      end
    end

    def network_subject(client_address)
      client_address ? digest("ip", client_address) : LOCAL_LIMIT_SUBJECT
    end

    def with_email_limits(email_key)
      # The send row serializes issuance and verification for the same address.
      EmailChallengeLimit.with_bucket("email_send", email_key) do |sends|
        failures = EmailChallengeLimit.find_or_create_by!(operation: "email_failure", subject_key: email_key)
        yield sends, failures
      end
    end

    def normalize_email(address)
      return unless address.is_a?(String)

      email = address.strip.downcase
      email if email.bytesize <= 320 && URI::MailTo::EMAIL_REGEXP.match?(email) && email.split("@", 2).last.include?(".")
    end

    def deliver_code(email, otp)
      EmailChallengeMailer.with(email:, otp:).code.deliver_now
      true
    rescue StandardError
      Rails.logger.warn("Email challenge delivery failed")
      false
    end

    def matches_code?(challenge, otp)
      otp.is_a?(String) && OTP_FORMAT.match?(otp) &&
        ActiveSupport::SecurityUtils.secure_compare(challenge.otp_key, digest(challenge.challenge_key, otp))
    end

    def digest(purpose, value)
      key = Rails.application.key_generator.generate_key("email challenge lookup", 32)
      OpenSSL::HMAC.hexdigest("SHA256", key, "#{purpose}:#{value}")
    end
  end
end
