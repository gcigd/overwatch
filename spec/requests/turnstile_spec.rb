require "rails_helper"
require "net/http"

RSpec.describe "Turnstile for access codes", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:email) { "reader@example.test" }
  let(:environment) { "production" }
  let(:site_key) { "synthetic-site-key" }
  let(:secret_key) { "synthetic-private-key" }
  let(:preview) { "true" }
  let(:http) { instance_double(Net::HTTP) }
  let(:approved) { cloudflare(success: true, hostname: "lumetral.com", "error-codes": []) }
  let(:messages) { ActionMailer::Base.deliveries }

  before do
    freeze_time
    messages.clear
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(environment))
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("LUMETRAL_TURNSTILE_SITE_KEY").and_return(site_key)
    allow(ENV).to receive(:[]).with("LUMETRAL_TURNSTILE_SECRET_KEY").and_return(secret_key)
    allow(ENV).to receive(:[]).with("LUMETRAL_TURNSTILE_PREVIEW").and_return(preview)

    # Only the external Siteverify exchange is simulated.
    allow(Net::HTTP).to receive(:start).with("challenges.cloudflare.com", 443, use_ssl: true,
      open_timeout: 3, read_timeout: 5, write_timeout: 3).and_yield(http)
  end

  after { messages.clear }

  def cloudflare(body)
    Net::HTTPOK.new("1.1", "200", "OK").tap do |reply|
      allow(reply).to receive(:body).and_return(body.to_json)
    end
  end

  def send_code(token)
    post access_path, params: { email:, "cf-turnstile-response" => token }
  end

  def resend(token)
    post resend_access_path, params: { "cf-turnstile-response" => token }
  end

  def otp
    messages.last.body.decoded[/\b[0-9]{6}\b/]
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def request_logs
    output = StringIO.new
    capture = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(capture)
    yield
    output.string.lines.map(&:strip)
  ensure
    Rails.logger.stop_broadcasting_to(capture)
  end

  shared_examples "local access" do
    it "sends and resends without a widget, script, provider request or credentials" do
      expect(Net::HTTP).not_to receive(:start)
      get access_path
      expect(response.body).not_to include("turnstile")
      send_code(nil)
      follow_redirect!
      expect(response.body).not_to include("turnstile")
      travel 60.seconds
      resend(nil)
      expect(messages.size).to eq(2)
      post verify_access_path, params: { otp: }
      expect(response).to redirect_to(onboarding_path)
    end
  end

  context "in development" do
    let(:environment) { "development" }
    let(:site_key) { nil }
    let(:secret_key) { nil }

    context "without a preview setting" do
      let(:preview) { nil }
      include_examples "local access"
    end

    context "with preview off" do
      let(:preview) { "false" }
      include_examples "local access"
    end

    it "uses only the documented test pair and fails closed through a preview outage" do
      get access_path
      expect(page.at_css("#turnstile")).to be_nil # Avoid shadowing Cloudflare's window.turnstile API.
      expect(page.at_css("#turnstile-widget")["data-sitekey"]).to eq("1x00000000000000000000AA")
      expect(response.body).not_to include(Turnstile::TEST_SECRET_KEY)
      allow(http).to receive(:request).and_raise(SocketError)
      send_code("dummy")
      expect(response).to have_http_status(:service_unavailable)
      expect(page.at_css("#turnstile-widget")).to be_present
      expect(messages).to be_empty

      expect(http).to receive(:request).twice do |request|
        expect(URI.decode_www_form(request.body).to_h["secret"]).to eq("1x0000000000000000000000000000000AA")
        cloudflare(success: true, hostname: "example.com")
      end
      send_code("dummy")
      travel 60.seconds
      resend("dummy")
      expect(messages.size).to eq(2)
      expect(TurnstileRedemption.count).to eq(0)
    end
  end

  context "in test even with preview requested" do
    let(:environment) { "test" }
    include_examples "local access"
  end

  it "ignores preview in production, validates both forms over HTTPS and keeps OTP entry independent" do
    get access_path
    expect(page.at_css("form[action='/access'] #turnstile-widget[data-execution='render']:not([hidden])")["data-sitekey"]).to eq(site_key)
    expect(response.body).not_to include(secret_key, Turnstile::TEST_SITE_KEY)
    tokens = %w[first second]
    expect(http).to receive(:request).twice do |request|
      expect(request.method).to eq("POST")
      expect(request.path).to eq("/turnstile/v0/siteverify")
      expect(URI.decode_www_form(request.body).to_h).to eq("secret" => secret_key, "response" => tokens.shift)
      approved
    end
    send_code("first")
    follow_redirect!
    resend_form = page.at_css("form[action='/access/resend']")
    expect(resend_form.at_css("#turnstile-widget[data-execution='execute'][hidden]")["data-sitekey"]).to eq(site_key)
    expect(resend_form.at_css("input[type=hidden][name='cf-turnstile-response']")["value"]).to be_blank
    expect(page.at_css("[data-resend-code-wait-seconds-value='60'] button[data-resend-code-target='button']")).to be_present
    expect(page.at_css("script[src*='challenges.cloudflare.com'], iframe")).to be_nil
    expect(page.at_css("form[action='/access/verify'] [data-sitekey], form[action='/access/verify'] input[name='cf-turnstile-response']")).to be_nil
    expect(page.at_css("form[action='/access/verify'] input[name='otp']")).to be_present
    travel 60.seconds
    resend("second")
    expect(messages.size).to eq(2)
    post verify_access_path, params: { otp: }
    expect(response).to redirect_to(onboarding_path)
  end

  it "fails closed without keys or with any test key, preserving other pages and existing challenges" do
    allow(http).to receive(:request).once.and_return(approved)
    send_code("first")
    travel 60.seconds

    [nil, "", Turnstile::TEST_SITE_KEY, "2x00000000000000000000AB", "1x00000000000000000000BB",
      "2x00000000000000000000BB", "3x00000000000000000000FF"].each do |key|
      allow(ENV).to receive(:[]).with("LUMETRAL_TURNSTILE_SITE_KEY").and_return(key)
      send_code("test")
      expect(response).to have_http_status(:service_unavailable)
      expect(page.at_css("#turnstile-widget")).to be_nil
    end

    allow(ENV).to receive(:[]).with("LUMETRAL_TURNSTILE_SITE_KEY").and_return(site_key)
    [nil, " ", Turnstile::TEST_SECRET_KEY, "2x0000000000000000000000000000000AA",
      "3x0000000000000000000000000000000AA", " #{Turnstile::TEST_SECRET_KEY} "].each do |key|
      allow(ENV).to receive(:[]).with("LUMETRAL_TURNSTILE_SECRET_KEY").and_return(key)
      resend("test")
      expect(response).to have_http_status(:service_unavailable)
      expect(page.at_css("input[name='otp']")).to be_present
    end
    expect(messages.size).to eq(1)
    get root_path
    expect(response).to have_http_status(:ok)
    post verify_access_path, params: { otp: }
    expect(response).to redirect_to(onboarding_path)
    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it "rejects missing and malformed tokens even on direct requests with bypass parameters" do
    expect(Net::HTTP).not_to receive(:start)
    post access_path, params: { email:, LUMETRAL_TURNSTILE_PREVIEW: "false", skip_turnstile: true }
    expect(response).to have_http_status(:unprocessable_content)
    [" ", "a" * 2049, ["test"], { value: "test" }].each do |bad|
      send_code(bad)
      expect(response).to have_http_status(:unprocessable_content)
      expect(page.at_css("[role='alert']").text).to include("security check")
    end
    expect(messages).to be_empty
    expect(EmailChallengeLimit.where(operation: "email_send")).to be_empty
    expect(EmailChallengeLimit.find_by!(operation: "ip_send").used).to eq(5)
  end

  it "checks the network limit first on both routes" do
    expect(http).to receive(:request).once.and_return(approved)
    send_code("first")
    EmailChallengeLimit.find_by!(operation: "ip_send").update!(used: 20)
    travel 60.seconds
    send_code("another")
    expect(response).to have_http_status(:too_many_requests)
    resend("another")
    expect(response).to have_http_status(:too_many_requests)
    expect(response.headers["Retry-After"]).to be_present
    expect(messages.size).to eq(1)
  end

  it "rejects duplicate, invalid, expired and wrong-host tokens and recovers with fresh tokens" do
    invalid = cloudflare(success: false, "error-codes": ["invalid-input-response"])
    expired = cloudflare(success: false, "error-codes": ["timeout-or-duplicate"])
    wrong_host = cloudflare(success: true, hostname: "example.com")
    allow(http).to receive(:request).and_return(invalid, approved, expired, wrong_host, approved, approved)
    send_code("invalid")
    expect(response).to have_http_status(:unprocessable_content)
    expect(messages).to be_empty
    send_code("first")
    original = EmailChallenge.sole
    travel 60.seconds
    [nil, "expired", "wrong-host", "first"].each do |token|
      resend(token)
      expect(response).to have_http_status(:unprocessable_content)
      expect(messages.size).to eq(1)
      expect(EmailChallenge.sole).to eq(original)
      expect(EmailChallengeLimit.find_by!(operation: "email_send").used).to eq(1)
    end
    resend("fresh")
    expect(messages.size).to eq(2)
    expect(EmailChallenge.sole).not_to eq(original)
    expect(TurnstileRedemption.pluck(:token_digest)).to contain_exactly(*%w[first fresh].map { |token| Digest::SHA256.hexdigest(token) })
  end

  it "treats provider failures as temporary, preserves email quota and still accepts the original code" do
    allow(http).to receive(:request).and_raise(Net::OpenTimeout)
    send_code("first")
    expect(response).to have_http_status(:service_unavailable)
    expect(messages).to be_empty
    expect(EmailChallengeLimit.where(operation: "email_send")).to be_empty
    allow(http).to receive(:request).and_return(approved)
    send_code("retry")
    original = EmailChallenge.sole
    travel 60.seconds
    allow(http).to receive(:request).and_raise(Net::ReadTimeout)
    resend("timeout")
    expect(response).to have_http_status(:service_unavailable)
    malformed = cloudflare(nil)
    allow(malformed).to receive(:body).and_return("{")
    [Net::HTTPBadGateway.new("1.1", "502", "Bad Gateway"), malformed, cloudflare([]),
      cloudflare(success: true), cloudflare(success: "true", hostname: "lumetral.com"),
      cloudflare(success: false, "error-codes": ["internal-error"])].each do |reply|
      allow(http).to receive(:request).and_return(reply)
      resend("unavailable")
      expect(response).to have_http_status(:service_unavailable)
      expect(page.at_css("#access-error[role='alert']").text).to include("temporarily unavailable")
      expect(page.at_css("form[action='/access/resend'] #turnstile-widget[data-execution='execute'][hidden]")).to be_present
    end
    expect(messages.size).to eq(1)
    expect(EmailChallenge.sole).to eq(original)
    expect(EmailChallengeLimit.find_by!(operation: "email_send").used).to eq(1)
    post verify_access_path, params: { otp: }
    expect(response).to redirect_to(onboarding_path)
  end

  it "cleans up old token digests on subsequent production approvals" do
    allow(http).to receive(:request).and_return(approved)
    send_code("old")
    travel 5.minutes + 1.second
    resend("new")
    expect(TurnstileRedemption.sole.token_digest).to eq(Digest::SHA256.hexdigest("new"))
  end

  [Net::HTTPHeaderSyntaxError, Zlib::DataError].each do |failure|
    it "recovers from #{failure} on both routes without disclosing details or changing the pending code" do
      allow(http).to receive(:request).and_raise(failure, "private provider details")
      expect(request_logs { send_code("failed-send") }).to eq(["turnstile operation=send result=unavailable count=1"])
      expect(response).to have_http_status(:service_unavailable)
      expect(page.at_css("#access-error[role='alert']").text).to include("temporarily unavailable")
      expect(messages).to be_empty
      expect(EmailChallenge.count).to eq(0)
      expect(EmailChallengeLimit.where(operation: "email_send")).to be_empty

      allow(http).to receive(:request).and_return(approved)
      send_code("retry-send")
      expect(messages.size).to eq(1)
      original = EmailChallenge.sole
      travel 60.seconds
      allow(http).to receive(:request).and_raise(failure, "private provider details")
      expect(request_logs { resend("failed-resend") }).to eq(["turnstile operation=resend result=unavailable count=1"])
      expect(response).to have_http_status(:service_unavailable)
      expect(page.at_css("#access-error[role='alert']").text).to include("temporarily unavailable")
      expect(messages.size).to eq(1)
      expect(EmailChallenge.sole.attributes).to eq(original.attributes)
      expect(EmailChallengeLimit.find_by!(operation: "email_send").used).to eq(1)

      allow(http).to receive(:request).and_return(approved)
      resend("retry-resend")
      expect(messages.size).to eq(2)
      expect(EmailChallenge.sole).not_to eq(original)
      post verify_access_path, params: { otp: }
      expect(response).to redirect_to(onboarding_path)
    end
  end

  it "logs only fixed operation and outcome counts and filters the widget response" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    expect(filter.filter("cf-turnstile-response" => "private").values).to eq(["[FILTERED]"])
    counts = request_logs do
      allow(http).to receive(:request).and_return(approved)
      send_code("private-token")
      resend(nil)
      allow(http).to receive(:request).and_raise(SocketError, "private-error")
      resend("private-retry")
    end
    expect(counts).to eq([
      "turnstile operation=send result=approved count=1",
      "turnstile operation=resend result=rejected count=1",
      "turnstile operation=resend result=unavailable count=1"
    ])
  end
end
