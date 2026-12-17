class RegistrationsController < ApplicationController
  before_action :prevent_indexing
  before_action :no_store, :require_verified_email
  after_action :verify_authorized

  def new
    authorize :registration
    @registration = Registration.new
  end

  def create
    authorize :registration
    @registration = Registration.new(registration_params)
    token = EmailChallenge.redeem(session[:verification_token]) do |challenge|
      user = User.find_by(email_key: challenge.email_key) || @registration.save(challenge)
      Session.issue!(user) if user
    end

    if token
      start_session(token)
    elsif @registration.errors.any?
      render :new, status: :unprocessable_content
    else
      restart_access
    end
  rescue ActiveRecord::RecordNotUnique
    if User.exists?(username: @registration.username)
      @registration.errors.add(:username, :taken)
    else
      @registration.errors.add(:base, :retry_registration)
    end
    render :new, status: :conflict
  end

  private

  def registration_params
    ActionController::Parameters.new(request.request_parameters).permit(:username, :age_confirmation, :agreement, :terms, :privacy)
  end

  def require_verified_email
    if current_user
      redirect_to member_path, status: :see_other
    elsif !EmailChallenge.verified_access(session[:verification_token])
      restart_access
    end
  end

  def restart_access
    reset_access_session
    flash[:access_error] = "start_again"
    redirect_to access_path, status: :see_other
  end
end
