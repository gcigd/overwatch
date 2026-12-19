require "net/http"

class Turnstile
  SITEVERIFY = URI("https://challenges.cloudflare.com/turnstile/v0/siteverify")
  TEST_SITE_KEY = "1x00000000000000000000AA"
  TEST_SECRET_KEY = "1x0000000000000000000000000000000AA"
  TEST_KEY = /\A[123]x0+[A-Z]{2}\z/

  class << self
    def required?
      Rails.env.production? || preview?
    end

    def site_key
      return TEST_SITE_KEY if preview?
      return unless Rails.env.production?

      key = ENV["LUMETRAL_TURNSTILE_SITE_KEY"]
      key if key != secret_key && production_key?(key) && production_key?(secret_key)
    end

    def verify(token, operation:)
      return :approved unless required?

      result = validate(token)
      # Only emit the counter inside otherwise silenced access requests.
      Rails.logger.log_at(:info) do
        Rails.logger.info("turnstile operation=#{operation} result=#{result} count=1")
      end
      result
    end

    private

    def preview?
      Rails.env.development? && ENV["LUMETRAL_TURNSTILE_PREVIEW"] == "true"
    end

    def secret_key
      preview? ? TEST_SECRET_KEY : ENV["LUMETRAL_TURNSTILE_SECRET_KEY"]
    end

    def production_key?(key)
      key.present? && !key.match?(/\s/) && !TEST_KEY.match?(key)
    end

    def validate(token)
      return :unavailable unless site_key
      return :rejected unless token.is_a?(String) && token.bytesize <= 2048 && token.present?

      response = siteverify(token)
      return :unavailable unless response.is_a?(Hash)
      if response["success"] == false
        errors = response["error-codes"]
        return :rejected if errors.is_a?(Array) && errors.intersect?(%w[invalid-input-response timeout-or-duplicate missing-input-response])
        return :unavailable
      end
      return :unavailable unless response["success"] == true && response["hostname"].is_a?(String)
      return :unavailable unless response.fetch("error-codes", []) == []
      return :rejected unless response["hostname"] == (preview? ? "example.com" : "lumetral.com")
      return :rejected unless preview? || TurnstileRedemption.claim(token)

      :approved
    end

    def siteverify(token)
      request = Net::HTTP::Post.new(SITEVERIFY)
      request.set_form_data(secret: secret_key, response: token)
      response = Net::HTTP.start(SITEVERIFY.host, SITEVERIFY.port, use_ssl: true,
        open_timeout: 3, read_timeout: 5, write_timeout: 3) { |http| http.request(request) }
      JSON.parse(response.body) if response.is_a?(Net::HTTPOK) && response.body.present?
    rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError,
      Net::ProtocolError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Zlib::Error, JSON::ParserError
      nil
    end
  end
end
