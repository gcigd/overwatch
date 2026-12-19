require "rails_helper"

RSpec.describe EmailChallenge, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let(:email) { "reader@example.test" }

  before { ActionMailer::Base.deliveries.clear }
  after { ActionMailer::Base.deliveries.clear }

  def delivered_otp
    ActionMailer::Base.deliveries.last.body.decoded[/\b[0-9]{6}\b/]
  end

  it "keeps the address encrypted and the code and challenge token out of raw database attributes" do
    token = described_class.request_code(email)
    otp = delivered_otp
    row = described_class.connection_pool.with_connection do |connection|
      connection.select_one("SELECT email, email_key, challenge_key, otp_key FROM email_challenges")
    end

    expect(row.fetch("email")).not_to include(email)
    expect(row.fetch("email_key")).to match(/\A[0-9a-f]{64}\z/)
    expect(row.fetch("email_key")).not_to eq(Digest::SHA256.hexdigest(email))
    expect(row.fetch("challenge_key")).not_to eq(token)
    expect(row.fetch("otp_key")).to match(/\A[0-9a-f]{64}\z/)
    expect(row.fetch("otp_key")).not_to eq(Digest::SHA256.hexdigest(otp))

    described_class.verify_code(token, otp)
    expect(described_class.sole.otp_key).to be_nil
  end

  it "accepts the code before expiry and expires the separate verification proof" do
    freeze_time do
      token = described_class.request_code(email)

      travel 599.seconds
      proof = described_class.verify_code(token, delivered_otp)
      expect(described_class.verified_email(proof)).to eq(email)

      travel 10.minutes
      expect(described_class.verified_email(proof)).to be_nil
    end
  end

  it "enforces three sends per normalized email and resets the fixed window" do
    freeze_time do
      quota_expires_at = EmailChallengeLimit::WINDOW.from_now
      3.times do
        expect(described_class.request_code(" READER@example.test ")).to be_a(String)
        travel 60.seconds
      end
      expect(described_class.request_code(email)).to eq(quota_expires_at:)
      expect(described_class.request_code("another@example.test")).to be_a(String)

      travel 12.minutes
      expect(described_class.request_code(email)).to be_a(String)
    end
  end

  it "invalidates the original challenge when a replacement is sent" do
    freeze_time do
      token = described_class.request_code(email)
      code = delivered_otp
      travel EmailChallenge::RESEND_SPACING
      replacement = described_class.request_code(email)
      expect(described_class.verify_code(token, code)).to eq(:invalid)
      proof = described_class.verify_code(replacement, delivered_otp)
      expect(described_class.verified_email(proof)).to eq(email)
    end
  end

  it "invalidates the pending challenge after the fifth failure across a resend and window boundary" do
    freeze_time do
      token = described_class.request_code(email)
      4.times { expect(described_class.verify_code(token, nil)).to eq(:invalid) }

      travel 8.minutes
      token = described_class.request_code(email)
      otp = delivered_otp

      travel 6.minutes + 59.seconds
      expect(described_class.verify_code(token, nil)).to eq(:limited)
      expect(described_class.request_code(email)).to eq(quota_expires_at: 1.second.from_now)

      travel 1.second
      expect(described_class.verify_code(token, otp)).to eq(:invalid)
      expect(described_class.request_code(email)).to be_a(String)
    end
  end

  it "starts the email failure window when the send first checks the quota" do
    freeze_time do
      described_class.request_code(email)
      travel 8.minutes
      token = described_class.request_code(email)

      travel 1.minute
      4.times { expect(described_class.verify_code(token, nil)).to eq(:invalid) }

      travel 6.minutes
      expect(described_class.verify_code(token, nil)).to eq(:invalid)
      expect(described_class.verify_code(token, delivered_otp)).to be_a(String)
    end
  end

  it "counts all local verification attempts independently of sends and resets the window" do
    freeze_time do
      100.times { expect(described_class.verify_code(nil, nil)).to eq(:invalid) }
      expect(described_class.verify_code(nil, nil)).to eq(:limited)

      token = described_class.request_code(email)
      expect(described_class.verify_code(token, delivered_otp)).to eq(:limited)

      travel 15.minutes
      expect(described_class.verify_code(nil, nil)).to eq(:invalid)
    end
  end

  describe "concurrent requests" do
    self.use_transactional_tests = false

    after do
      EmailChallenge.delete_all
      EmailChallengeLimit.delete_all
      TurnstileRedemption.delete_all
    end

    def concurrently(&operation)
      ready = Queue.new
      start = Queue.new
      workers = Array.new(2) do
        Thread.new do
          ready.push(true)
          start.pop
          ActiveRecord::Base.connection_pool.with_connection(&operation)
        end
      end
      2.times { ready.pop }
      2.times { start.push(true) }
      workers.map(&:value)
    ensure
      workers&.each(&:join)
    end

    it "allows one simultaneous resend for the same normalized email" do
      results = concurrently { described_class.request_code(email) }

      expect(results).to contain_exactly(be_a(String), :limited)
      expect(ActionMailer::Base.deliveries.size).to eq(1)
    end

    it "accepts a concurrent Turnstile redemption only once across different email addresses" do
      allow(Turnstile).to receive(:required?).and_return(true)
      allow(Turnstile).to receive(:site_key).and_return("synthetic-site-key")
      allow(Turnstile).to receive(:siteverify).and_return("success" => true, "hostname" => "lumetral.com")

      results = concurrently do
        described_class.request_code("#{SecureRandom.hex}@example.test", turnstile_token: "same-token")
      end

      expect(results).to contain_exactly(be_a(String), :turnstile_rejected)
      expect(ActionMailer::Base.deliveries.size).to eq(1)
      expect(TurnstileRedemption.count).to eq(1)
      expect(EmailChallengeLimit.where(operation: "email_send").count).to eq(1)
    end

    it "allows only one proof when the same correct code is submitted simultaneously" do
      token = described_class.request_code(email)
      otp = delivered_otp

      results = concurrently { described_class.verify_code(token, otp) }

      expect(results).to contain_exactly(be_a(String), :invalid)
      expect(described_class.where.not(verified_at: nil).count).to eq(1)
    end

    it "charges at most the remaining local send and verify attempts" do
      19.times { described_class.request_code(nil) }
      99.times { described_class.verify_code(nil, nil) }

      expect(concurrently { described_class.request_code(nil) }).to contain_exactly(:invalid, include(quota_expires_at: be > Time.current))
      expect(concurrently { described_class.verify_code(nil, nil) }).to contain_exactly(:invalid, :limited)
    end

    it "commits the last allowed email failure and prevents further attempts on its challenge" do
      token = described_class.request_code(email)
      4.times { described_class.verify_code(token, nil) }

      expect(concurrently { described_class.verify_code(token, nil) }).to contain_exactly(:invalid, :limited)
      expect(described_class.request_code(email)).to include(quota_expires_at: be > Time.current)
    end
  end
end
