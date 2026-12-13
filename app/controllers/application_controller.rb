class ApplicationController < ActionController::Base
  include Pundit::Authorization

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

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

  def start_session(token)
    reset_session
    cookies.encrypted[:overwatch_access] = {
      value: token, expires: Session::LIFETIME.from_now, httponly: true,
      same_site: :lax, secure: request.ssl?
    }
    redirect_to member_path, status: :see_other
  end
end
