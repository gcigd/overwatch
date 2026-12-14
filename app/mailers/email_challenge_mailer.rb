class EmailChallengeMailer < ActionMailer::Base
  def code
    @otp = params.fetch(:otp)
    mail(to: params.fetch(:email), subject: I18n.t("access.mailer.subject"))
  end
end
