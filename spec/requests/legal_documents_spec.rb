require "rails_helper"

RSpec.describe "Legal documents", type: :request do
  documents = {
    "terms" => [ "Terms of Use", "6. Availability and changes", "privacy" ],
    "privacy" => [ "Privacy Notice", "6. Changes to this notice", "terms" ]
  }

  documents.each do |key, (title, last_section, other_key)|
    it "renders the current English #{key} draft independently of request parameters" do
      get legal_document_path(key), params: { version: "obsolete", locale: "es", document: other_key },
        headers: { "Accept-Language" => "es-MX" }

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      article = page.at_css("article")
      expect(page.at_css("html")["lang"]).to eq("en")
      expect(page.at_css("title").text).to eq(title)
      expect(article.at_css("h1").text).to eq(title)
      expect(article.at_css('[role="note"]').text).to include("synthetic details")
      expect(article.text).to include("Test version: #{LegalDocument.current_versions.fetch(key)}",
        "Lumetral Example Operator (synthetic)", "January 1, 2000 (synthetic review date)", last_section)
      expect(article.text).not_to include("obsolete", "lumetral.com")
      expect(article.at_css('a[href="mailto:contact@lumetral.example"]')).to be_present
      related_link = article.at_css("nav a[href='#{legal_document_path(other_key)}']")
      expect(related_link.text).to eq(documents.fetch(other_key).first)
    end
  end

  it "renders the privacy region example and semantic sections and lists" do
    get legal_document_path("privacy")

    page = Nokogiri::HTML(response.body)
    expect(page.at_css("section h3").text).to eq("Account closure")
    expect(page.css("section ul li")).not_to be_empty
    expect(page.at_css("article").text).to include("application, database, images, backups and email use Example Region")
  end

  it "returns a useful 404 for an unknown document without selecting a fallback" do
    get legal_document_path("unknown", version: LegalDocument.current_versions.fetch("terms"))

    expect(response).to have_http_status(:not_found)
    expect(response.body).to include("We couldn’t find this page.")
    expect(response.body).not_to include("Test version:")
  end

  it "returns 404 for a locale outside the first cut" do
    get "/es/legal/terms"

    expect(response).to have_http_status(:not_found)
  end

  it "hides the draft content outside the local environments" do
    allow(Rails.env).to receive(:local?).and_return(false)

    get legal_document_path("terms")

    expect(response).to have_http_status(:not_found)
    expect(response.body).to be_empty
  end
end
