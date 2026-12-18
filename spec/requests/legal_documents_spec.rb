require "rails_helper"

RSpec.describe "Legal documents", type: :request do
  documents = {
    "/legal/terms" => [ "Terms of Use", "/legal/privacy" ],
    "/legal/privacy" => [ "Privacy Notice", "/legal/terms" ]
  }

  documents.each do |path, (title, related_path)|
    it "renders #{title} in English" do
      get path, params: { version: "obsolete", locale: "es", document: related_path },
        headers: { "Accept-Language" => "es-MX" }

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML5(response.body)
      article = page.at_css("article")
      expect(page.at_css("html")["lang"]).to eq("en")
      expect(page.at_css("title").text).to eq(title)
      expect(article["lang"]).to eq("en")
      expect(article.at_css("h1").text).to eq(title)
      expect(article.text.squish).to include("Version: #{LegalAcceptance::CURRENT_VERSION}", "Lumetral operates")
      expect(article.at_css("time[datetime='2026-12-13']").text).to eq("December 13, 2026")
      expect(article.text).not_to include("obsolete", "The date this final version is published.")
      expect(article.text).not_to match(/\[[^\]]+\]/)
      expect(article.at_css('a[href="mailto:contacto@lumetral.com"]')).to be_present
      expect(article.at_css("nav a[href='#{related_path}']")).to be_present
      expect(page.css("footer nav a").map { |link| link["href"] }).to eq(documents.keys)
      expect(page.css("footer nav [aria-current='page']").map { |link| link["href"] }).to eq([path])
    end
  end

  it "describes the hosting region and lists the providers in the privacy notice" do
    get privacy_notice_path

    article = Nokogiri::HTML5(response.body).at_css("article")
    expect(article.css("section ul li")).not_to be_empty
    expect(article.text.squish).to include("Heroku’s United States region", "Mailgun")
  end

  it "returns a useful 404 for an unknown document" do
    get "/legal/unknown"

    expect(response).to have_http_status(:not_found)
    expect(response.body).to include("We couldn’t find this page.")
    expect(Nokogiri::HTML5(response.body).at_css("footer [aria-current]")).to be_nil
  end

  it "returns 404 for a locale outside the first cut" do
    get "/es/legal/terms"

    expect(response).to have_http_status(:not_found)
  end
end
