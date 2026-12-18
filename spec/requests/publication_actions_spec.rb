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

  it "keeps the menu for the author after leaving the channel, until the session expires" do
    publication
    membership.destroy!
    cookies[:overwatch_access] = session_cookie_for(author)
    get publication_path(publication)
    expect(page.at_css("main button[aria-label='Publication actions']")).to be_present

    travel Session::LIFETIME + 1.second do
      get publication_path(publication)
      expect(response).to have_http_status(:ok)
      expect(page.at_css("main h1").text).to eq(publication.title)
      expect(page.at_css("[data-controller='publication-actions']")).to be_nil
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
