class ApplicationController < ActionController::Base
  include Pundit::Authorization

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  rescue_from ActionDispatch::Http::Parameters::ParseError do
    no_store
    head :bad_request
  end

  helper_method :current_user

  private

  def pundit_user
    current_user
  end

  def current_user
    current_session&.user
  end

  def current_session
    return @current_session if defined?(@current_session)

    @current_session = Session.resume(cookies.encrypted[:overwatch_access])
  end

  def report_public_read_failure(error)
    Rails.logger.warn("Public content could not be loaded (#{error.class})")
    # Rendering the retry page must not trigger another account lookup.
    @current_session = nil unless @current_session&.association(:user)&.loaded?
    response.status = :service_unavailable
  end

  def start_session(token)
    destination = access_destination
    reset_session
    cookies.encrypted[:overwatch_access] = {
      value: token, expires: Session::LIFETIME.from_now, httponly: true,
      same_site: :lax, secure: Rails.env.production? || request.ssl?
    }
    redirect_to destination, status: :see_other
  end

  def access_destination
    slug = session.delete(:return_to_channel)
    slug ? channel_path(slug) : member_path
  end

  def reset_access_session
    slug = session[:return_to_channel]
    reset_session
    session[:return_to_channel] = slug if slug
  end
end
