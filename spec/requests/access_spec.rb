require "rails_helper"

RSpec.describe "Passwordless access", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:email) { "reader@example.test" }
  let(:browser_session_key) { Rails.application.config.session_options.fetch(:key) }

  before { ActionMailer::Base.deliveries.clear }
  after { ActionMailer::Base.deliveries.clear }

  def verify_email(address = email)
    post access_path, params: { email: address }
    expect(response).to redirect_to(access_path)
    expect(ActionMailer::Base.deliveries.last.to).to eq([address.strip.downcase])

    post verify_access_path, params: { otp: delivered_otp }
  end

  def delivered_otp
    ActionMailer::Base.deliveries.last.body.decoded[/\b[0-9]{6}\b/]
  end

  def registration_fields(**overrides)
    LegalAcceptance::CURRENT_VERSIONS.merge(
      "username" => "public_reader", "age_confirmation" => "yes", "agreement" => "yes"
    ).merge(overrides.stringify_keys)
  end

  def register(**overrides)
    post onboarding_path, params: registration_fields(**overrides)
  end

  it "shows the English entry point and protects onboarding and the member page" do
    get root_path
    expect(response.body).to include(access_path)

    get access_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Your email stays private.")
    page = Nokogiri::HTML5(response.body)
    expect(page.css("header nav a").map { |link| [link.text, link["href"]] }).to eq([["Explore publications", root_path]])
    expect(page.css("main a[href='#{root_path}'], a[href='#{new_publication_path}'], a[href='#{new_channel_path}']")).to be_empty
    expect(response.headers["Cache-Control"]).to eq("no-store")

    get member_path
    expect(response).to redirect_to(access_path)

    get onboarding_path
    expect(response).to redirect_to(access_path)

    expect { register }.not_to change(User, :count)
    expect(response).to redirect_to(access_path)
  end

  it "keeps an unverified or expired challenge out of onboarding" do
    freeze_time do
      post access_path, params: { email: }
      get onboarding_path
      expect(response).to redirect_to(access_path)

      travel 1.minute
      verify_email
      expect(response).to redirect_to(onboarding_path)

      travel 10.minutes
      expect { register }.not_to change(User, :count)
      expect(response).to redirect_to(access_path)
    end
  end

  it "rejects an expired code even if the browser still has the challenge" do
    freeze_time do
      post access_path, params: { email: }
      travel EmailChallenge::LIFETIME
      post verify_access_path, params: { otp: delivered_otp }
      expect(response).to have_http_status(:unprocessable_content)
      get onboarding_path
      expect(response).to redirect_to(access_path)
    end
  end

  it "reserves a failed delivery attempt and allows a retry after the cooldown" do
    freeze_time do
      allow(EmailChallengeMailer).to receive(:with).and_raise(IOError)
      expect { post access_path, params: { email: } }.not_to change(EmailChallenge, :count)
      expect(response).to have_http_status(:service_unavailable)

      allow(EmailChallengeMailer).to receive(:with).and_call_original
      post access_path, params: { email: }
      expect(response).to have_http_status(:too_many_requests)
      travel EmailChallenge::RESEND_SPACING
      verify_email
      expect(response).to redirect_to(onboarding_path)
    end
  end

  it "keeps credentials and malformed sensitive form bodies out of request logs" do
    allow(SecureRandom).to receive(:random_number).and_call_original
    allow(SecureRandom).to receive(:random_number).with(1_000_000).and_return(10_203)
    output = StringIO.new
    log_capture = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(log_capture)
    Rails.logger.debug("Request log capture")

    post access_path, params: { email: }
    challenge_token = session[:challenge_token]
    code = delivered_otp
    post verify_access_path, params: { otp: code }
    expect(response).to redirect_to(onboarding_path)
    proof = session[:verification_token]
    expect([challenge_token, proof]).to all(be_present)

    [access_path, verify_access_path, onboarding_path,
      create_channel_path, create_publication_path, "http://www.example.com//access//verify.json"].each do |path|
      post path, params: '{"private":"malformed-private-body"', headers: { "CONTENT_TYPE" => "application/json" }
      expect(response).to have_http_status(:bad_request), "POST #{path} returned #{response.status}"
    end
    expect(output.string).to include("Request log capture")
    patch publication_path(SecureRandom.uuid), params: '{"publication":{"title":"malformed-private-body"',
      headers: { "CONTENT_TYPE" => "application/json" }
    expect(response).to have_http_status(:bad_request)
    expect(output.string).not_to include(email, code, challenge_token, proof, "malformed-private-body")
  ensure
    Rails.logger.stop_broadcasting_to(log_capture)
  end

  it "recovers from an incorrect code using the same browser challenge" do
    post access_path, params: { email: }
    follow_redirect!
    code_form = Nokogiri::HTML5(response.body).at_css("form[action='#{verify_access_path}']")
    expect(code_form.css("input[name='otp']").size).to eq(1)
    expect(code_form.at_css("input[name='otp'][autocomplete='one-time-code']")["aria-describedby"]).to eq("code-help")
    expect(response.body).not_to include(email, delivered_otp)

    wrong = delivered_otp == "000000" ? "000001" : "000000"
    post verify_access_path, params: { otp: wrong }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("The code is invalid")
    field = Nokogiri::HTML5(response.body).at_css("input[name='otp'][autofocus][aria-invalid='true']")
    expect(field["aria-describedby"].split).to contain_exactly("code-help", "access-error")
    expect(response.body).not_to include(wrong)

    post verify_access_path, params: { otp: delivered_otp }
    expect(response).to redirect_to(onboarding_path)
  end

  it "starts the same browser countdown on each page load and enforces resend spacing on the server" do
    freeze_time do
      post access_path, params: { email: }
      follow_redirect!
      countdown = "[data-controller='resend-code'][data-resend-code-wait-seconds-value='60']"
      resend_button = "#{countdown} form[action='#{resend_access_path}'] button:not([disabled])"
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("#{resend_button} [data-resend-code-target='countdown'][hidden]")).to be_present
      expect(page.at_css("#{countdown} [role='status']")).to be_present

      travel 59.seconds
      get access_path
      expect(Nokogiri::HTML5(response.body).at_css(resend_button)).to be_present
      expect { post resend_access_path }.not_to change { ActionMailer::Base.deliveries.size }
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to be_nil
      expect(Nokogiri::HTML5(response.body).at_css("[role='alert']").text).to include("Wait at least 60 seconds")

      travel 1.second
      get access_path
      expect(Nokogiri::HTML5(response.body).at_css(resend_button)).to be_present
      expect { post resend_access_path }.to change { ActionMailer::Base.deliveries.size }.by(1)
      expect(response).to redirect_to(access_path)
    end
  end

  it "shows the remaining email quota wait only on a rejected resend" do
    freeze_time do
      post access_path, params: { email: }
      2.times do
        travel 1.minute
        post resend_access_path
        expect(response).to redirect_to(access_path)
      end
      follow_redirect!
      countdown = "[data-resend-code-wait-seconds-value='60']"
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css(countdown)).to be_present
      expect(page.at_css("#access-error")).to be_nil
      expect(response.headers["Retry-After"]).to be_nil

      travel 1.minute
      expect { post resend_access_path }.not_to change { ActionMailer::Base.deliveries.size }
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to eq("720")
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("#access-error").text).to include("The code request limit resets in 12 minutes.")
      expect(page.at_css(countdown)).to be_present

      get access_path
      expect(Nokogiri::HTML5(response.body).at_css("#access-error")).to be_nil
      expect(response.headers["Retry-After"]).to be_nil

      travel 11.minutes + 59.seconds
      post resend_access_path
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to eq("1")
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("#access-error").text).to include("The code request limit resets in 1 second.")
      expect(page.at_css(countdown)).to be_present

      travel 1.second
      expect { post resend_access_path }.to change { ActionMailer::Base.deliveries.size }.by(1)
      expect(response).to redirect_to(access_path)
    end
  end

  it "shows the network quota wait when the network quota rejects the resend" do
    freeze_time do
      post access_path, params: { email: }
      network_limit = EmailChallengeLimit.find_by!(operation: "ip_send", subject_key: EmailChallenge::LOCAL_LIMIT_SUBJECT)
      network_limit.update!(used: EmailChallenge::IP_SEND_LIMIT - 1)

      travel 59.seconds
      post resend_access_path
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to be_nil

      travel 2.seconds
      expect { post resend_access_path }.not_to change { ActionMailer::Base.deliveries.size }
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to eq("839")
      expect(Nokogiri::HTML5(response.body).at_css("#access-error").text).to include("The code request limit resets in 13 minutes and 59 seconds.")
    end
  end

  it "reports when the quota resets while preparing the resend form" do
    freeze_time do
      post access_path, params: { email: }
      network_limit = EmailChallengeLimit.find_by!(operation: "ip_send", subject_key: EmailChallenge::LOCAL_LIMIT_SUBJECT)
      network_limit.update!(used: EmailChallenge::IP_SEND_LIMIT)
      travel EmailChallengeLimit::WINDOW - 1.second

      lookups = 0
      allow(EmailChallenge).to receive(:pending_email).and_wrap_original do |pending_email, token|
        address = pending_email.call(token)
        lookups += 1
        travel 2.seconds if lookups == 2
        address
      end

      expect { post resend_access_path }.not_to change { ActionMailer::Base.deliveries.size }
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to eq("0")
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("#access-error").text).to include("The code request limit has reset.")
      expect(page.at_css("[data-resend-code-wait-seconds-value='60']")).to be_present
    end
  end

  it "uses only the address appended by the trusted router and keeps another client independent" do
    allow(Rails.configuration.x.lumetral).to receive(:trust_heroku_router).and_return(true)
    first = open_session
    second = open_session

    EmailChallenge::IP_SEND_LIMIT.times do |index|
      first.post access_path, params: { email: "" }, headers: {
        "X-Forwarded-For" => "198.51.100.#{index + 1}, 192.0.2.10"
      }
      expect(first.response).to have_http_status(:unprocessable_content)
    end

    first.post access_path, params: { email: }, headers: {
      "X-Forwarded-For" => "198.51.100.200, ::ffff:192.0.2.10",
      "Forwarded" => "for=192.0.2.11",
      "Client-IP" => "192.0.2.11"
    }
    expect(first.response).to have_http_status(:too_many_requests)
    expect(first.response.headers["Retry-After"]).to be_nil

    second.post access_path, params: { email: }, headers: {
      "X-Forwarded-For" => "192.0.2.11", "X-Forwarded-Host" => "untrusted.example.test"
    }
    expect(second.response).to have_http_status(:see_other)
    expect(URI(second.response.location)).to have_attributes(path: access_path, host: "www.example.com")
    expect(ActionMailer::Base.deliveries.size).to eq(1)
    keys = EmailChallengeLimit.where(operation: "ip_send").pluck(:subject_key)
    expect(keys.size).to eq(2)
    expect(keys).to all(match(/\A[0-9a-f]{64}\z/))
  end

  it "groups malformed router entries and missing addresses into the conservative bucket" do
    allow(Rails.configuration.x.lumetral).to receive(:trust_heroku_router).and_return(true)
    post access_path, params: { email: "" }, headers: { "X-Forwarded-For" => "192.0.2.30, invalid" }
    post verify_access_path, params: { otp: "000000" }

    expect(EmailChallengeLimit.find_by!(operation: "ip_send").subject_key).to eq(EmailChallenge::LOCAL_LIMIT_SUBJECT)
    expect(EmailChallengeLimit.find_by!(operation: "ip_verify").subject_key).to eq(EmailChallenge::LOCAL_LIMIT_SUBJECT)
  end

  it "registers only the verified email and both canonical legal versions together" do
    verify_email("  READER@example.test  ")
    expect(response).to redirect_to(onboarding_path)
    pending_cookie = cookies[browser_session_key]

    follow_redirect!
    expect(response.body).to include("Choose your public identity", "Terms of Use", "Privacy Notice")
    expect(response.body).not_to include(email, delivered_otp)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    form = Nokogiri::HTML5(response.body).at_css("form[action='#{onboarding_path}']")
    expect(form.css("a[href^='/legal/'][target='_blank'][rel='noopener']").map { |link| link["href"] })
      .to eq([terms_of_use_path, privacy_notice_path])
    LegalAcceptance::CURRENT_VERSIONS.each do |document, version|
      expect(form.at_css("input[name='#{document}']")["value"]).to eq(version)
    end

    get member_path
    expect(response).to redirect_to(access_path)

    expect do
      register(email: "other@example.test", user_id: 1, age_confirmed_at: "2000-01-01")
    end.to change(User, :count).by(1).and change(LegalAcceptance, :count).by(2).and change(Session, :count).by(1)
    expect(response).to redirect_to(member_path)

    user = User.sole
    expect(user).to have_attributes(email:, username: "public_reader", age_confirmed_at: be_present)
    expect(user.legal_acceptances.pluck(:document, :version).to_h).to eq(LegalAcceptance::CURRENT_VERSIONS)
    expect(user.legal_acceptances.pluck(:accepted_at).uniq).to eq([user.age_confirmed_at])
    expect(user.ciphertext_for(:email)).not_to include(email)
    expect(user.inspect).not_to include(email)

    follow_redirect!
    expect(response.body).to include("@public_reader", "Sign out")
    expect(response.body).not_to include(email, delivered_otp)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    account = Nokogiri::HTML5(response.body).at_css("main")
    expect(account.at_css("h1").text).to eq("Account")
    expect(account.css("a").map { |link| link["href"] }).to eq([new_publication_path, new_channel_path, root_path])
    expect(account.at_css("form[action='#{session_path}'] input[name='_method']")["value"]).to eq("delete")

    replay = ActionDispatch::Integration::Session.new(Rails.application)
    replay.cookies[browser_session_key] = pending_cookie
    expect { replay.post onboarding_path, params: registration_fields }.not_to change(Session, :count)
    expect(replay.response).to have_http_status(:see_other)
    expect(URI.parse(replay.response.location).path).to eq(access_path)
  end

  it "requires affirmative age, explicit agreement and a valid username, then allows correction" do
    verify_email

    expect do
      register(username: "admin", age_confirmation: "no", agreement: nil)
    end.not_to change(User, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include('value="admin"', "Confirm that you are at least 16", "Accept both displayed documents")
    expect(LegalAcceptance.count).to eq(0)

    register(username: "admin")
    expect(response.body).to include("Use a valid, non-reserved username")
    expect(LegalAcceptance.count).to eq(0)

    register(username: "corrected_reader")
    expect(response).to redirect_to(member_path)
    expect(User.sole.username).to eq("corrected_reader")
  end

  it "rejects the previous legal versions until the user explicitly accepts the current pair" do
    verify_email

    expect { register(terms: "lumetral-v2", privacy: "lumetral-v2") }.not_to change(User, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(LegalAcceptance.count).to eq(0)
    form = Nokogiri::HTML5(response.body).at_css("form[action='#{onboarding_path}']")
    expect(form.at_css("input[name=agreement]")["checked"]).to be_nil
    expect(form.at_css("input[name=terms]")["value"]).to eq("lumetral-v3")
    expect(form.at_css("input[name=privacy]")["value"]).to eq("lumetral-v3")

    register
    expect(response).to redirect_to(member_path)
    expect(User.sole.legal_acceptances.pluck(:document, :version).to_h).to eq(
      "terms" => "lumetral-v3", "privacy" => "lumetral-v3"
    )
  end

  it "refreshes a stale legal selection without carrying forward consent" do
    verify_email
    old_selection = registration_fields
    current = LegalAcceptance::CURRENT_VERSIONS.merge("privacy" => "next-privacy-version")
    stub_const("LegalAcceptance::CURRENT_VERSIONS", current)

    expect { post onboarding_path, params: old_selection }.not_to change(User, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("The legal versions changed", 'value="public_reader"', 'value="next-privacy-version"')
    agreement = Nokogiri::HTML(response.body).at_css("input[name=agreement]")
    expect(agreement["checked"]).to be_nil
    expect(agreement["aria-invalid"]).to eq("true")
    expect(LegalAcceptance.count).to eq(0)

    register
    expect(response).to redirect_to(member_path)
    expect(LegalAcceptance.pluck(:document, :version).to_h).to eq(current)
  end

  it "preserves the verified challenge when a username is taken" do
    verify_email
    register

    delete session_path
    verify_email("another@example.test")

    expect { register }.not_to change(LegalAcceptance, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("That username is unavailable", 'value="public_reader"')
    expect(User.count).to eq(1)

    register(username: "another_reader")
    expect(response).to redirect_to(member_path)
    expect(User.count).to eq(2)
    expect(LegalAcceptance.count).to eq(4)
  end

  it "rolls back user and acceptance writes if session persistence raises a uniqueness conflict" do
    verify_email
    allow(Session).to receive(:issue!).and_raise(ActiveRecord::RecordNotUnique)

    expect { register }.not_to change(User, :count)
    expect(LegalAcceptance.count).to eq(0)
    expect(response).to have_http_status(:conflict)
    expect(response.body).to include("We could not complete your account")

    allow(Session).to receive(:issue!).and_call_original
    register
    expect(response).to redirect_to(member_path)
    expect(LegalAcceptance.count).to eq(2)
  end

  it "revokes the signed-in session on logout and signs in again with a new challenge" do
    freeze_time do
      verify_email
      register
      old_cookie = cookies["overwatch_access"]
      expect(old_cookie).to be_present

      expect { delete session_path }.to change(Session, :count).by(-1)
      expect(response).to redirect_to(access_path)

      cookies["overwatch_access"] = old_cookie
      get member_path
      expect(response).to redirect_to(access_path)

      travel 60.seconds
      expect { verify_email("READER@EXAMPLE.TEST") }.not_to change(User, :count)
      expect(response).to redirect_to(member_path)
      expect(cookies["overwatch_access"]).not_to eq(old_cookie)
      expect(LegalAcceptance.count).to eq(2)

      follow_redirect!
      expect(response.body).to include("@public_reader")
    end
  end

  it "denies member access when the stored session expires" do
    freeze_time do
      verify_email
      register

      travel Session::LIFETIME
      get member_path
      expect(response).to redirect_to(access_path)
    end
  end
end
