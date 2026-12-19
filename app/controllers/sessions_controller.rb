class SessionsController < ApplicationController
  before_action :prevent_indexing
  before_action :no_store
  before_action :remember_channel, only: :new
  before_action :redirect_signed_in, except: :destroy
  after_action :verify_authorized

  def new
    authorize :session
    return redirect_to onboarding_path if EmailChallenge.verified_access(session[:verification_token])

    @code_step = session[:challenge_token].present? && params[:restart] != "yes"
    set_resend_form
  end

  def create
    authorize :session
    send_code(request.request_parameters["email"], code_step: false)
  end

  def resend
    authorize :session
    email = EmailChallenge.pending_email(session[:challenge_token])
    return redirect_to access_path(restart: "yes"), status: :see_other unless email

    send_code(email, code_step: true)
  end

  def verify
    authorize :session
    proof = EmailChallenge.verify_code(session[:challenge_token], request.request_parameters["otp"], client_address:)
    return render_access_error(proof, code_step: true) if proof.is_a?(Symbol)

    token = EmailChallenge.redeem(proof) do |challenge|
      user = User.find_by(email_key: challenge.email_key)
      Session.issue!(user) if user
    end
    return start_session(token) if token

    reset_access_session
    session[:verification_token] = proof
    redirect_to onboarding_path, status: :see_other
  end

  def destroy
    authorize :session
    current_session&.delete
    cookies.delete(:overwatch_access, secure: Rails.env.production? || request.ssl?, httponly: true, same_site: :lax)
    reset_session
    redirect_to access_path, status: :see_other
  end

  private

  def remember_channel
    slug = params[:channel]
    session[:return_to_channel] = slug if Channel.valid_slug?(slug)
  end

  def redirect_signed_in
    redirect_to access_destination if current_user
  end

  def send_code(email, code_step:)
    result = EmailChallenge.request_code(email, client_address:, resend: code_step,
      turnstile_token: request.request_parameters["cf-turnstile-response"])
    case result
    in { quota_expires_at: }
      render_access_error(:quota_limited, code_step:, quota_expires_at:)
    in Symbol
      render_access_error(result, code_step:)
    in String => token
      reset_access_session
      session[:challenge_token] = token
      redirect_to access_path, status: :see_other
    end
  end

  def render_access_error(result, code_step:, quota_expires_at: nil)
    @code_step = code_step
    set_resend_form
    @access_error, status = case result
    when :quota_limited then [ :limited, :too_many_requests ]
    when :limited then [ action_name == "resend" ? :resend_limited : :limited, :too_many_requests ]
    when :unavailable then [ :delivery_unavailable, :service_unavailable ]
    when :turnstile_rejected then [ result, :unprocessable_content ]
    when :turnstile_unavailable then [ result, :service_unavailable ]
    else
      [ code_step ? :invalid_code : :invalid_email, :unprocessable_content ]
    end

    if code_step && quota_expires_at
      @resend_retry_after = [(quota_expires_at - Time.current).ceil, 0].max
      response.set_header("Retry-After", @resend_retry_after.to_s)
    end
    render :new, status:
  end

  def set_resend_form
    @show_resend = @code_step && EmailChallenge.pending_email(session[:challenge_token]).present?
  end

  def client_address
    request.get_header("overwatch.router_client_address")
  end
end
