require "uri"

module WebMetadataHelper
  def publication_excerpt(description)
    text = description.gsub(/[[:space:]]+/, " ").strip
    return t("web_metadata.description") if text.empty?
    return text if text.length <= 200

    "#{text[0, 199].rstrip}…"
  end

  def social_metadata_tags(path, title:, description:)
    origin = public_web_origin
    return unless origin

    url = "#{origin}#{path}"
    image = "#{origin}/lumetral-social-r1.png"
    brand = t("public_navigation.brand")
    open_graph = {
      "og:type" => "website",
      "og:site_name" => brand,
      "og:locale" => t("web_metadata.open_graph_locale"),
      "og:url" => url,
      "og:title" => title,
      "og:description" => description,
      "og:image" => image,
      "og:image:type" => "image/png",
      "og:image:width" => 1200,
      "og:image:height" => 630,
      "og:image:alt" => brand
    }
    twitter = {
      "twitter:card" => "summary_large_image",
      "twitter:title" => title,
      "twitter:description" => description,
      "twitter:image" => image,
      "twitter:image:alt" => brand
    }
    safe_join([
      tag.link(rel: "canonical", href: url),
      *open_graph.map { |property, content| tag.meta(property:, content:) },
      *twitter.map { |name, content| tag.meta(name:, content:) }
    ], "\n")
  end

  private

  def public_web_origin
    configured = Rails.configuration.x.lumetral.public_origin
    return if configured.blank?

    url = URI.parse(configured)
    return unless url.is_a?(URI::HTTP) && url.host.present? &&
      url.path.empty? && url.query.nil? && url.fragment.nil? && url.userinfo.nil?
    return configured if url.scheme == "https"
    return unless Rails.env.development? || Rails.env.test?

    configured if %w[localhost 127.0.0.1 [::1]].include?(url.host)
  rescue URI::InvalidURIError
    nil
  end
end
