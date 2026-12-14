require "rails_helper"

RSpec.describe "Home", type: :request do
  it "shows the empty feed and links to both legal documents" do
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
      [ [ "Terms of Use", terms_of_use_path ], [ "Privacy Notice", privacy_notice_path ] ]
    )
  end

  it "shows the public feed and legal links while participation is paused" do
    allow(Rails.configuration.x.lumetral).to receive(:participation_open).and_return(false)

    get root_path

    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("main h2").text).to eq("No publications yet.")
    expect(page.css("footer nav a").map { |link| link["href"] }).to eq([terms_of_use_path, privacy_notice_path])
    expect(page.at_css("a[href='#{access_path}']")).to be_nil
  end
end
