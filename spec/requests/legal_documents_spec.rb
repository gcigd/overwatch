require "rails_helper"

RSpec.describe "Legal documents", type: :request do
  documents = {
    "/legal/terms" => [ "Terms of Use", "/legal/privacy", %w[
      who-operates-lumetral your-account what-you-post rules-for-using-lumetral availability-and-changes
    ] ],
    "/legal/privacy" => [ "Privacy Notice", "/legal/terms", %w[
      who-is-responsible-and-how-to-contact-us what-data-we-use-and-why who-may-receive-data
      requests-about-your-data changes-to-this-notice
    ] ]
  }

  documents.each do |path, (title, related_path, section_ids)|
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
      expect(article.at_css("header").text.squish).to include("Effective date December 19, 2026", "Version: lumetral-v3")
      expect(article.text.squish).to include("Lumetral operates")
      expect(article.at_css("time[datetime='2026-12-19']").text).to eq("December 19, 2026")
      expect(article.text).not_to include("obsolete", "The date this final version is published.")
      expect(article.text).not_to match(/\[[^\]]+\]/)
      expect(article.at_css('a[href="mailto:contacto@lumetral.com"]')).to be_present
      related_link = article.at_css("header nav a[href='#{related_path}']")
      expect(related_link.text).to eq(documents.fetch(related_path).first)
      expect(page.css("footer nav a").map { |link| link["href"] }).to eq(documents.keys)
      expect(page.css("footer nav [aria-current='page']").map { |link| link["href"] }).to eq([path])
    end

    it "links to every section of #{title} while keeping the clauses outside the disclosure" do
      get path

      page = Nokogiri::HTML5(response.body)
      article = page.at_css("article")
      index = article.at_css("details")
      headings = article.css("section > h2")
      links = index.css("nav a")

      expect(index.at_css("summary").text).to eq("On this page")
      expect(index["open"]).to be_nil
      expect(index.css("section")).to be_empty
      expect(headings.map { |heading| heading["id"] }).to eq(section_ids)
      expect(headings.map { |heading| heading["tabindex"] }).to all(eq("-1"))
      expect(links.map { |link| [ link["href"], link.text ] }).to eq(
        headings.map { |heading| [ "##{heading["id"]}", heading.text.squish ] }
      )
      expect(article.css("nav a").size).to eq(6)
      expect(page.at_css("body > header nav a[href='/']")).to be_present

      back_to_top = article.element_children.last.at_css("a")
      expect(back_to_top.text).to eq("Back to top")
      expect(back_to_top["href"]).to eq("#main-content")
      expect(page.at_css("main#main-content")["tabindex"]).to eq("-1")
    end
  end

  it "describes U.S. services and email processing without naming providers" do
    get privacy_notice_path

    article = Nokogiri::HTML5(response.body).at_css("article")
    section = article.at_css("#who-may-receive-data").parent
    expect(section.css("ul")).to be_empty
    expect(section.css("p").map { |paragraph| paragraph.text.squish }).to eq([
      "Other people can see public channel details and posts. A public post shows its author's username. " \
        "We use your email address privately for access and related communications.",
      "We use U.S. services to host Lumetral, store and recover data, and send access codes. " \
        "Our email provider may process your messages in the U.S. or elsewhere.",
      "We may also disclose data to comply with a legal obligation or a valid request from a competent authority."
    ])
    expect(article.text).not_to match(/Heroku|Mailgun|Dynadot/i)
  end

  it "returns a useful 404 for an unknown document" do
    get "/legal/unknown"

    expect(response).to have_http_status(:not_found)
    expect(response.body).to include("We couldn’t find this page.")
    page = Nokogiri::HTML5(response.body)
    expect(page.at_css("main a[href='/']").text).to eq("Back to home")
    expect(page.at_css("footer [aria-current]")).to be_nil
  end

  it "returns 404 for a locale outside the first cut" do
    get "/es/legal/terms"

    expect(response).to have_http_status(:not_found)
  end
end
