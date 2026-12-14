class EmailChallengeMailer < ActionMailer::Base
  default from: -> { Rails.configuration.x.lumetral.access_from }

  def code
    @otp = params.fetch(:otp)
    mail(to: params.fetch(:email), subject: I18n.t("access.mailer.subject"))
  end
end
