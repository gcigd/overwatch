class PwaController < ApplicationController
  def manifest
    response.headers["Content-Language"] = I18n.locale.to_s
    render json: {
      name: t("public_navigation.brand"),
      short_name: t("public_navigation.brand"),
      id: "/",
      start_url: "/",
      scope: "/",
      description: t("web_metadata.description"),
      lang: I18n.locale,
      dir: "ltr",
      display: "standalone",
      theme_color: "#FFFFFF",
      background_color: "#F9FAFB",
      icons: [192, 512].map do |size|
        { src: "/overwatch-#{size}-r1.png", sizes: "#{size}x#{size}", type: "image/png", purpose: "any" }
      end
    }, content_type: "application/manifest+json"
  end
end
