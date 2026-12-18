require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Publication actions", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("trail_writer") }
  let(:owner) { create_channel_user("trail_owner") }
  let(:channel) { Channel.create!(owner:, name: "Trails", description: "Trail reports", slug: "trails") }
  let(:membership) { channel.channel_memberships.create!(user: author) }
  let(:publication) do
    membership
    Publication.create!(author:, channel:, attempt_id: SecureRandom.uuid, title: "Trail report", description: "Open today.")
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def link_data
    page.at_css("article[data-controller='publication-link']")
  end

  it "puts the author's disclosure beside Back to home and outside the title card" do
    cookies[:overwatch_access] = session_cookie_for(author)
    get publication_path(publication)

    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    back = page.at_css("main article a[href='/']")
    expect(back.text.squish).to eq("← Back to home")
    trigger = back.next_element.at_css("button[aria-label='Publication actions']")
    expect(trigger["type"]).to eq("button")
    expect(trigger["aria-expanded"]).to eq("false")
    expect(trigger.at_css("svg[aria-hidden=true]")).to be_present
    expect(back.parent.at_css("##{trigger['aria-controls']}[hidden]")).to be_present
    expect(back.parent.next_element.at_css("h1").text).to eq(publication.title)
    expect(page.at_css("head script[type=importmap]")).to be_present
  end

  it "connects Copy link with an empty announcement and a hidden read-only alternative" do
    cookies[:overwatch_access] = session_cookie_for(author)
    get publication_path(publication)

    panel = page.at_css("#publication-actions")
    expect(panel.parent["data-action"].split).to include("mousedown->publication-actions#preserveButtonFocus")
    button = panel.at_css("button[type=button]")
    expect(button.text.squish).to eq("Copy link")
    expect(button["data-action"].split).to eq(%w[publication-link#copy publication-actions#close])
    expect(link_data.at_css("[data-publication-link-target=trigger]")["aria-controls"]).to eq(panel["id"])
    expect(link_data["data-publication-link-copied-value"]).to eq("Link copied")
    expect(link_data.at_css("[role=status][data-publication-link-target=status]").text).to be_empty
    manual = link_data.at_css("label[hidden][data-publication-link-target=manual]")
    expect(manual.text.squish).to eq("Copy the link manually")
    expect(manual.at_css("input[readonly][data-publication-link-target=address]")).to be_present
  end

  it "uses the configured public origin and a stable route that a visitor can read after an edit" do
    origin = "https://lumetral.example:8443"
    allow(Rails.configuration.x.lumetral).to receive(:public_origin).and_return(origin)
    cookies[:overwatch_access] = session_cookie_for(author)
    path = publication_path(publication)
    get path, params: { from: "/member", utm_source: "preview" }, headers: { "X-Forwarded-Host" => "proxy.example" }

    expect(link_data["data-publication-link-origin-value"]).to eq(origin)
    expect(link_data["data-publication-link-path-value"]).to eq("/events/#{publication.id}")
    url = origin + link_data["data-publication-link-path-value"]
    expect(page.at_css("link[rel=canonical]")["href"]).to eq(url)

    visitor = open_session
    visitor.get(url)
    expect(visitor.response).to have_http_status(:ok)
    expect(visitor.response.body).not_to include("Copy link", "Copy the link manually")
    publication.update!(title: "Revised trail report")
    visitor.get(url)
    expect(visitor.response).to have_http_status(:ok)
    expect(Nokogiri::HTML5(visitor.response.body).at_css("main h1").text).to eq(publication.title)

    get path
    expect(link_data["data-publication-link-path-value"]).to eq(path)
    expect(link_data["data-publication-link-origin-value"]).to eq(origin)
  end

  it "leaves the origin to the browser on Heroku when configuration is absent or invalid" do
    host! "lumetral-c9f9a53a4a41.herokuapp.com"
    https!
    cookies[:overwatch_access] = session_cookie_for(author)

    [nil, "", "http://lumetral.example", "https://user:secret@lumetral.example",
     "https://lumetral.example/path", "https://lumetral.example?from=test", "https://lumetral.example#section"].each do |origin|
      allow(Rails.configuration.x.lumetral).to receive(:public_origin).and_return(origin)
      get publication_path(publication), params: { returnTo: "/member", token: "private" },
        headers: { "X-Forwarded-Host" => "proxy.example" }

      expect(link_data["data-publication-link-origin-value"]).to be_nil
      expect(link_data["data-publication-link-path-value"]).to eq("/events/#{publication.id}")
      expect(page.at_css("link[rel=canonical]")).to be_nil
    end
  end

  it "keeps the menu for the author after leaving the channel, until the session expires" do
    publication
    membership.destroy!
    cookies[:overwatch_access] = session_cookie_for(author)
    get publication_path(publication)
    expect(page.at_css("main button[aria-label='Publication actions']")).to be_present
    expect(link_data).to be_present

    travel Session::LIFETIME + 1.second do
      get publication_path(publication)
      expect(response).to have_http_status(:ok)
      expect(page.at_css("main h1").text).to eq(publication.title)
      expect(page.at_css("[data-controller='publication-actions']")).to be_nil
      expect(link_data).to be_nil
    end
  end

  it "keeps public reads free of author controls for guests, the channel owner and another member" do
    member = create_channel_user("trail_reader")
    channel.channel_memberships.create!(user: member)
    [nil, owner, member].each do |reader|
      cookies[:overwatch_access] = session_cookie_for(reader) if reader
      get publication_path(publication)

      expect(response).to have_http_status(:ok)
      expect(page.at_css("main h1").text).to eq(publication.title)
      expect(page.css("main button, [data-controller='publication-actions']")).to be_empty
      expect(link_data).to be_nil
    end
  end

  it "does not add controls to feeds or unavailable details even for a signed-in author" do
    publication
    cookies[:overwatch_access] = session_cookie_for(author)
    [root_path, channel_path(channel.slug)].each do |path|
      get path
      expect(page.at_css("article a[href='#{publication_path(publication)}'] time")).to be_present
      expect(page.at_css("[data-controller='publication-actions']")).to be_nil
    end

    get publication_path(SecureRandom.uuid)
    expect(response).to have_http_status(:not_found)
    expect(page.at_css("[data-controller='publication-actions']")).to be_nil
  end
end
