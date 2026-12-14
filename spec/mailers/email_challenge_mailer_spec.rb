require "rails_helper"

RSpec.describe EmailChallengeMailer, type: :mailer do
  it "delivers the six digits through the local adapter without logging the private message" do
    address = "mailer@example.test"
    otp = "012345"
    output = StringIO.new
    log_capture = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to(log_capture)

    expect do
      described_class.with(email: address, otp:).code.deliver_now
    end.to change(ActionMailer::Base.deliveries, :size).by(1)

    message = ActionMailer::Base.deliveries.last
    expect(message.from).to eq(["access@example.test"])
    expect(message.to).to eq([address])
    expect(message.subject).to eq("Your Lumetral access code")
    expect(message.body.decoded).to include("Your Lumetral access code is #{otp}", "10 minutes")
    expect(output.string).not_to include(address, otp)
    expect(ActionMailer::Base.logger).to be_nil
  ensure
    Rails.logger.stop_broadcasting_to(log_capture)
    ActionMailer::Base.deliveries.clear
  end
end
