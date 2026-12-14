require "rails_helper"

RSpec.describe "Legal documents", type: :request do
  documents = {
    "/en/legal/terms" => [ "Terms of Use", "[legal name of the responsible person or entity]", "/en/legal/privacy" ],
    "/en/legal/privacy" => [ "Privacy Notice", "[Legal name of the responsible person or entity]", "/en/legal/terms" ]
  }

  documents.each do |path, (title, operator_marker, related_path)|
    it "renders #{title} in English while participation is paused" do
      allow(Rails.configuration.x.lumetral).to receive(:participation_open).and_return(false)

      get path, params: { version: "obsolete", locale: "es", document: related_path },
        headers: { "Accept-Language" => "es-MX" }

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML5(response.body)
      article = page.at_css("article")
      expect(page.at_css("html")["lang"]).to eq("en")
      expect(page.at_css("title").text).to eq(title)
      expect(article.at_css("h1").text).to eq(title)
      expect(article.text.squish).to include("Version: #{LegalAcceptance::CURRENT_VERSION}",
        operator_marker, "Effective date The date this final version is published.")
      expect(article.text).not_to include("obsolete")
      expect(article.at_css('a[href="mailto:contacto@lumetral.com"]')).to be_present
      expect(article.at_css("nav a[href='#{related_path}']")).to be_present
      expect(page.css("footer nav a").map { |link| link["href"] }).to eq(documents.keys)
    end
  end

  it "renders the processing regions marker and structured privacy lists" do
    get privacy_notice_path

    article = Nokogiri::HTML5(response.body).at_css("article")
    expect(article.css("section ul li")).not_to be_empty
    expect(article.text.squish).to include("[Specify the actual regions for the application, database, backups and email.]")
  end

  it "returns a useful 404 for an unknown document" do
    get "/en/legal/unknown"

    expect(response).to have_http_status(:not_found)
    expect(response.body).to include("We couldn’t find this page.")
  end

  it "returns 404 for a locale outside the first cut" do
    get "/es/legal/terms"

    expect(response).to have_http_status(:not_found)
  end
end
