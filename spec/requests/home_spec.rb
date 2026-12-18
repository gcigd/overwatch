require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Home", type: :request do
  include ChannelUsers

  it "shows the empty feed and links to both legal documents" do
    get root_path

    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("title").text).to eq("Lumetral")
    expect(page.at_css('meta[name="application-name"]')["content"]).to eq("Lumetral")
    expect(page.at_css('header [aria-current="page"]').text).to eq("Home")
    expect(page.css("header nav a").map { |link| link["href"] }).to eq([root_path, channels_path, access_path])
    expect(page.at_css("header a[href='#{new_publication_path}']")).to be_nil
    expect(page.at_css(".skip-link")["href"]).to eq("#main-content")
    expect(page.at_css("main")["id"]).to eq("main-content")
    expect(page.at_css("h1").text).to eq("Recent publications")
    expect(page.at_css("main h2").text).to eq("No publications yet.")
    expect(page.at_css("main a[href='#{channels_path}']").text).to eq("Channels")
    expect(page.css("footer nav a").map { |link| [ link.text, link["href"] ] }).to eq(
      [ [ "Terms of Use", terms_of_use_path ], [ "Privacy Notice", privacy_notice_path ] ]
    )
    expect(page.at_css("footer [aria-current]")).to be_nil
  end

  it "offers members access to Publish and marks the account and composer pages as current" do
    cookies[:overwatch_access] = session_cookie_for(create_channel_user("shell_reader"))
    get root_path

    page = Nokogiri::HTML5(response.body)
    expect(page.css("header nav a").map { |link| link["href"] }).to eq([root_path, channels_path, member_path])
    expect(page.at_css("header a[href='#{new_publication_path}']").text).to eq("Publish")

    [member_path, new_publication_path].each do |path|
      get path

      expect(response).to have_http_status(:ok)
      current_links = Nokogiri::HTML5(response.body).css("header [aria-current='page']")
      expect(current_links.map { |link| link["href"] }).to eq([path])
    end
  end
end
