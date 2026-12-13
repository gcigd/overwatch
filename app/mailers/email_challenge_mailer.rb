class EmailChallengeMailer < ActionMailer::Base
  default from: "access@example.test"

  def code
    @otp = params.fetch(:otp)
    mail(to: params.fetch(:email), subject: I18n.t("access.mailer.subject"))
  end
end
