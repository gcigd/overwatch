require "ipaddr"

module Overwatch
  class HerokuRequest
    def initialize(app)
      @app = app
    end

    def call(env)
      trust_router = Rails.configuration.x.lumetral.trust_heroku_router
      return @app.call(env) unless Rails.env.production? || trust_router

      forwarded_for = env.delete("HTTP_X_FORWARDED_FOR")
      protocol = env.delete("HTTP_X_FORWARDED_PROTO")
      env.delete("HTTP_FORWARDED")
      env.delete("HTTP_CLIENT_IP")
      env.delete("HTTP_X_FORWARDED_BY")
      env.delete("HTTP_X_FORWARDED_HOST")
      env.delete("HTTP_X_FORWARDED_PORT")
      env.delete("HTTP_X_FORWARDED_SCHEME")
      env.delete("HTTP_X_FORWARDED_SSL")

      if trust_router
        env["HTTP_X_FORWARDED_PROTO"] = protocol if %w[http https].include?(protocol)
        # The direct Heroku router appends its observed peer after incoming entries.
        address = verified_address(forwarded_for)
        if address
          env["overwatch.router_client_address"] = address
          env["HTTP_X_FORWARDED_FOR"] = address
        end
      end
      @app.call(env)
    end

    private

    def verified_address(forwarded)
      address = forwarded.to_s.rpartition(",").last.strip
      return if address.empty? || address.match?(/[\/%]/)

      IPAddr.new(address).native.to_s
    rescue IPAddr::Error
      nil
    end
  end
end
