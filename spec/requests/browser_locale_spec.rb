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

  it "uses the highest-priority supported language for just this request" do
    # Enable a second locale only in this example so selection is observable.
    original_locales = I18n.available_locales
    I18n.available_locales = [:en, :es]
    get terms_of_use_path, headers: { "Accept-Language" => "en;q=0.4, fr, es-MX;q=0.9" }
    expect(page_language).to eq("es")
    expect(Nokogiri::HTML5(response.body).at_css("article")["lang"]).to eq("en")
    expect(I18n.locale).to eq(:en)

    get terms_of_use_path, headers: { "Accept-Language" => "es;q=0, en-GB" }
    expect(page_language).to eq("en")
    get terms_of_use_path
    expect(page_language).to eq("en")
  ensure
    I18n.available_locales = original_locales
  end
end
