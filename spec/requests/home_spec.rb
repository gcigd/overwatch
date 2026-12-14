require "rails_helper"

RSpec.describe "Home", type: :request do
  it "shows the empty feed and links to both local legal documents" do
    get root_path

    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("title").text).to eq("Lumetral")
    expect(page.at_css('meta[name="application-name"]')["content"]).to eq("Lumetral")
    expect(page.at_css('header [aria-current="page"]').text).to eq("Home")
    expect(page.at_css("h1").text).to eq("Recent publications")
    expect(page.at_css("main h2").text).to eq("No publications yet.")
    expect(page.at_css("main a[href='#{channels_path}']").text).to eq("Channels")
    expect(page.css("footer nav a").map { |link| [ link.text, link["href"] ] }).to eq(
      [ [ "Terms of Use", legal_document_path("terms") ],
        [ "Privacy Notice", legal_document_path("privacy") ] ]
    )
  end

  it "shows the public feed when local access and draft legal documents are disabled" do
    allow(Rails.configuration.x.lumetral).to receive(:participation_open).and_return(false)
    allow(Rails.env).to receive(:local?).and_return(false)

    get root_path

    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("main h2").text).to eq("No publications yet.")
    expect(page.at_css("footer")).to be_nil
    expect(page.at_css("a[href='#{access_path}']")).to be_nil
  end
end
