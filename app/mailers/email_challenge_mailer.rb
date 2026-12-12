class EmailChallengeMailer < ActionMailer::Base
  default from: "access@example.test"

  def code
    @otp = params.fetch(:otp)
    mail(to: params.fetch(:email), subject: "Your Overwatch access code")
  end
end
