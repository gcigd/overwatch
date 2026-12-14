require "rails_helper"

RSpec.describe "Browser language", type: :request do
  def page_language
    Nokogiri::HTML5(response.body).at_css("html")["lang"]
  end

  it "renders English for regional English, unsupported languages, and missing preferences" do
    expect(I18n.available_locales).to eq([:en])
    [{ "Accept-Language" => "en-GB" }, { "Accept-Language" => "es-MX" }, {}].each do |headers|
      get(terms_of_use_path, headers:)
      expect(response).to have_http_status(:ok)
      expect(page_language).to eq("en")
      expect(response.headers.fetch("Vary").split(", ")).to include("Accept", "Accept-Language")
    end
  end

  context "with additional languages available" do
    around do |example|
      original_locales = I18n.available_locales
      I18n.available_locales = [:en, :es, :zh, :"zh-Hant"]
      example.run
    ensure
      I18n.available_locales = original_locales
    end

    it "uses the highest-priority supported language for just this request" do
      get terms_of_use_path, headers: { "Accept-Language" => "en;q=0.4, fr, es-MX;q=0.9" }
      expect(page_language).to eq("es")
      expect(Nokogiri::HTML5(response.body).at_css("article")["lang"]).to eq("en")
      expect(I18n.locale).to eq(:en)

      get terms_of_use_path, headers: { "Accept-Language" => "es;q=0, en-GB" }
      expect(page_language).to eq("en")
      get terms_of_use_path
      expect(page_language).to eq("en")
    end

    it "respects uppercase quality parameters, including zero" do
      get terms_of_use_path, headers: { "Accept-Language" => "es;Q=0, en;q=0.8" }
      expect(page_language).to eq("en")

      get terms_of_use_path, headers: { "Accept-Language" => "en;Q=0.4, es;q=0.8" }
      expect(page_language).to eq("es")
    end

    it "selects the closest supported parent before trying the next preference" do
      get terms_of_use_path, headers: { "Accept-Language" => "zh-Hant-TW, en;q=0.2" }
      expect(page_language).to eq("zh-Hant")

      get terms_of_use_path, headers: { "Accept-Language" => "zh-Hant-TW, zh-Hant;q=0, en;q=0.2" }
      expect(page_language).to eq("zh")
    end
  end
end
