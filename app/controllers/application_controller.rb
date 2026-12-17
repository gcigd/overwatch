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

  # Include error responses rendered by rescue_from in the request locale.
  def process_action(...)
    vary = response.headers["Vary"].to_s.split(",").map(&:strip)
    unless vary.include?("*") || vary.any? { |header| header.casecmp?("Accept-Language") }
      response.headers["Vary"] = (vary + ["Accept-Language"]).join(", ")
    end
    I18n.with_locale(browser_locale) { super }
  end

  def browser_locale
    locales = I18n.available_locales.index_by { |locale| locale.to_s.downcase }
    preferences = Rack::Utils.q_values(request.accept_language.to_s.downcase)
    excluded = preferences.filter_map { |tag, quality| tag if quality.zero? }
    # Prefer the most specific configured match (zh-Hant before zh for zh-Hant-TW).
    supported = (locales.keys - excluded).sort_by { |tag| -tag.length }
    preferences.sort_by.with_index { |(_, quality), index| [-quality, index] }.each do |tag, quality|
      next unless tag.present? && quality.positive?

      if tag == "*"
        # Explicit preferences take precedence over the wildcard for those languages.
        explicit = preferences.map(&:first)
        other = locales.except(*explicit).values.first
        return other if other
      else
        match = supported.find { |language| tag == language || tag.start_with?("#{language}-") }
        return locales[match] if match
      end
    end
    I18n.default_locale
  end

  def prevent_indexing
    response.headers["X-Robots-Tag"] = "noindex"
  end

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
