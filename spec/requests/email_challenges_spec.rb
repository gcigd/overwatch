require "rails_helper"

RSpec.describe "Email challenges", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:email) { "reader@example.test" }

  before { ActionMailer::Base.deliveries.clear }
  after { ActionMailer::Base.deliveries.clear }

  def request_code(address = email)
    post email_challenges_path, params: { email: address }, as: :json
    response.parsed_body["challenge_token"]
  end

  def verify_code(token, otp)
    post verify_email_challenges_path, params: { challenge_token: token, otp: }, as: :json
    response.parsed_body["verification_token"]
  end

  def delivered_otp
    ActionMailer::Base.deliveries.last.body.decoded[/\b[0-9]{6}\b/]
  end

  def incorrect_otp
    delivered_otp == "000000" ? "000001" : "000000"
  end

  it "issues a challenge and returns proof of the normalized email exactly once" do
    token = request_code("  READER@example.test  ")
    expect(response).to have_http_status(:created)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(ActionMailer::Base.deliveries.last.to).to eq([email])
    expect(delivered_otp).to match(/\A[0-9]{6}\z/)

    proof = verify_code(token, delivered_otp)
    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(response.parsed_body.keys).to eq(["verification_token"])
    expect(EmailChallenge.verified_email(proof)).to eq(email)
    expect(EmailChallenge.verified_email(token)).to be_nil

    verify_code(token, delivered_otp)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq("error" => "invalid_challenge")
  end

  it "returns the same safe error for wrong, expired and missing challenges" do
    freeze_time do
      token = request_code
      verify_code(token, incorrect_otp)
      expect(response).to have_http_status(:unprocessable_content)
      error = response.parsed_body

      travel 10.minutes
      verify_code(token, delivered_otp)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq(error)

      verify_code(nil, delivered_otp)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq(error)
    end
  end

  it "allows a valid retry after an incorrect code" do
    token = request_code
    verify_code(token, incorrect_otp)
    expect(response).to have_http_status(:unprocessable_content)

    expect(EmailChallenge.verified_email(verify_code(token, delivered_otp))).to eq(email)
    expect(response).to have_http_status(:ok)
  end

  it "keeps the address, code and challenge token out of request logs" do
    allow(SecureRandom).to receive(:random_number).and_call_original
    allow(SecureRandom).to receive(:random_number).with(1_000_000).and_return(10_203)
    output = StringIO.new
    log_capture = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(log_capture)

    token = request_code
    expect(delivered_otp).to eq("010203")
    proof = verify_code(token, delivered_otp)
    expect(response).to have_http_status(:ok)

    expect(output.string).not_to include(email, delivered_otp, token, proof)
  ensure
    Rails.logger.stop_broadcasting_to(log_capture)
  end

  it "keeps unparseable request bodies out of debug logs" do
    otp = "908172"
    output = StringIO.new
    log_capture = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(log_capture)
    Rails.logger.debug("Privacy test log capture")

    paths = [
      email_challenges_path,
      verify_email_challenges_path(format: :json),
      "http://www.example.com//email_challenges//verify"
    ]
    paths.each do |path|
      post path, params: %({"email":"#{email}","otp":"#{otp}"),
        headers: { "CONTENT_TYPE" => "application/json" }
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body).to eq("error" => "invalid_challenge")
      expect(response.headers["Cache-Control"]).to eq("no-store")
    end

    expect(output.string).to include("Privacy test log capture")
    expect(output.string).not_to include(email, otp)
  ensure
    Rails.logger.stop_broadcasting_to(log_capture)
  end

  it "rejects malformed email without sending a message" do
    expect { request_code(["invalid@example.test"]) }.not_to change(ActionMailer::Base.deliveries, :size)
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "enforces resend spacing and rotates the pending challenge" do
    freeze_time do
      first_token = request_code
      first_otp = delivered_otp

      travel 59.seconds
      expect { request_code }.not_to change(ActionMailer::Base.deliveries, :size)
      expect(response).to have_http_status(:too_many_requests)

      travel 1.second
      next_token = request_code
      expect(response).to have_http_status(:created)
      expect(next_token).not_to eq(first_token)

      verify_code(first_token, first_otp)
      expect(response).to have_http_status(:unprocessable_content)
      expect(EmailChallenge.verified_email(verify_code(next_token, delivered_otp))).to eq(email)
    end
  end

  it "commits the failed delivery's reservation and allows a later retry" do
    freeze_time do
      allow(EmailChallengeMailer).to receive(:with).and_raise(IOError, "delivery diagnostic")
      expect { request_code }.not_to change(EmailChallenge, :count)
      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to eq("error" => "delivery_unavailable")

      allow(EmailChallengeMailer).to receive(:with).and_call_original
      request_code
      expect(response).to have_http_status(:too_many_requests)

      travel 60.seconds
      expect { request_code }.to change(ActionMailer::Base.deliveries, :size).by(1)
      expect(response).to have_http_status(:created)
    end
  end

  it "uses the same local IP bucket for invalid requests and ignores forwarding headers" do
    20.times { request_code(nil) }

    post email_challenges_path, params: { email: }, as: :json,
      headers: { "X-Forwarded-For" => "192.0.2.10" }

    expect(response).to have_http_status(:too_many_requests)
    expect(ActionMailer::Base.deliveries).to be_empty
  end
end
