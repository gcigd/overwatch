require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Publication edit form", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("report_writer") }
  let(:owner) { create_channel_user("report_owner") }
  let(:channel) { Channel.create!(owner:, name: "Trails", description: "Trail reports", slug: "trails") }
  let(:publication) do
    channel.channel_memberships.create!(user: author)
    Publication.create!(author:, channel:, attempt_id: SecureRandom.uuid, title: "Trail report", description: "Bridge open.")
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def expect_unavailable
    expect(response).to have_http_status(:not_found)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    expect(page.at_css("main h1").text).to eq("Publication unavailable")
    expect(page.css("main input, main textarea, link[rel=canonical], meta[property^='og:']")).to be_empty
    expect(response.body).not_to include(publication.title, publication.description, publication.attempt_id)
  end

  it "opens Edit before Copy link and cancels back to the unchanged public detail" do
    cookies[:overwatch_access] = session_cookie_for(author)
    original = publication.reload.attributes
    detail = publication_path(publication)
    get detail, params: { from: "home" }
    actions = page.css("#publication-actions a, #publication-actions button")
    expect(actions.map { |action| action.text.squish }).to eq(["Edit", "Copy link", "Delete"])
    expect(actions.first["href"]).to eq("#{detail}/edit")

    get actions.first["href"]
    expect(response).to have_http_status(:ok)
    expect(page.at_css("main h1").text).to eq("Edit publication")
    expect(page.at_css("main dt").text).to eq("Channel")
    expect(page.css("main dd span").map(&:text)).to eq(["Trails", "/trails"])
    expect(page.css("main select, [name='publication[channel_id]'], [name='publication[attempt_id]']")).to be_empty
    cancel = page.css("main a").find { |link| link.text == "Cancel" }
    expect(cancel["href"]).to eq(detail)

    get cancel["href"]
    expect(response).to have_http_status(:ok)
    expect(page.at_css("main h1").text).to eq(publication.title)
    expect(publication.reload.attributes).to eq(original)
  end

  it "preserves the full text at the Unicode limits" do
    publication.update!(title: "🏞" * Publication::TITLE_LIMIT, description: "á" * Publication::DESCRIPTION_LIMIT)
    cookies[:overwatch_access] = session_cookie_for(author)
    get edit_publication_path(publication)

    expect(page.at_css("main input[name='publication[title]']")["value"]).to eq(publication.title)
    expect(page.at_css("main textarea[name='publication[description]']").text).to eq(publication.description)
  end

  it "keeps saved title line breaks that a single-line input would strip" do
    publication.update!(title: "Trail report\nNorth ridge")
    cookies[:overwatch_access] = session_cookie_for(author)
    get edit_publication_path(publication)

    expect(page.at_css("textarea[name='publication[title]']").text).to eq(publication.title)
  end

  it "uses the current saved text and composer help even after leaving the channel" do
    publication.update!(title: 'Creek "A" & <B>', description: "Crossing\n</textarea><script>unsafe()</script>")
    channel.channel_memberships.find_by!(user: author).destroy!
    cookies[:overwatch_access] = session_cookie_for(author)
    allow(Rails.configuration.x.lumetral).to receive(:public_origin).and_return("https://lumetral.example")

    get edit_publication_path(publication), params: { publication: { title: "Override", channel_id: SecureRandom.uuid } }
    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    expect(page.css("link[rel=canonical], meta[property^='og:'], main script")).to be_empty
    expect(page.at_css("main dd").text).to include(channel.name)
    expect(page.at_css("main input[required]")["value"]).to eq(publication.title)
    expect(page.at_css("main textarea[required]").text).to eq(publication.description)
    { title: 200, description: 10_000 }.each do |field, limit|
      input = page.at_css("main [name='publication[#{field}]']")
      expect(page.at_css("label[for='#{input['id']}']").text).to eq(field.to_s.capitalize)
      expect(page.at_css("##{input['aria-describedby']}").text).to eq("Required. Up to #{limit} characters.")
    end
    expect(response.body).not_to include("Override", publication.attempt_id, author.email)
  end

  it "returns the same unavailable page for guests, the owner and another member after an account switch" do
    member = create_channel_user("report_reader")
    channel.channel_memberships.create!(user: member)
    allow(Rails.configuration.x.lumetral).to receive(:public_origin).and_return("https://lumetral.example")
    path = edit_publication_path(publication)
    cookies[:overwatch_access] = session_cookie_for(author)
    get path
    expect(response).to have_http_status(:ok)

    [owner, member, nil].each do |reader|
      cookies[:overwatch_access] = reader && session_cookie_for(reader)
      get path, params: { author_id: author.id }
      expect_unavailable
    end
  end

  it "rejects the same edit link when the session expires" do
    cookies[:overwatch_access] = session_cookie_for(author)
    get edit_publication_path(publication)
    expect(response).to have_http_status(:ok)
    travel Session::LIFETIME + 1.second do
      get edit_publication_path(publication)
      expect_unavailable
    end
  end

  it "checks the path record and excludes missing, malformed and future publications" do
    cookies[:overwatch_access] = session_cookie_for(author)
    other = Publication.create!(author: owner, channel:, attempt_id: SecureRandom.uuid, title: "Other", description: "Other report")
    [other.id, SecureRandom.uuid, "invalid"].each do |id|
      get edit_publication_path(id), params: { id: publication.id }
      expect_unavailable
      expect(response.body).not_to include(other.description)
    end

    Publication.where(id: publication.id).update_all(published_at: 1.hour.from_now)
    get edit_publication_path(publication)
    expect_unavailable
  end

  it "offers a clean retry after a failed load and checks access again" do
    cookies[:overwatch_access] = session_cookie_for(author)
    path = edit_publication_path(publication)
    allow(Publication).to receive(:where).with(hash_including(:published_at))
      .and_raise(ActiveRecord::ConnectionNotEstablished, "private diagnostic")
    get path, params: { from: "private" }
    expect(response).to have_http_status(:service_unavailable)
    expect(response.body).not_to include("private diagnostic", publication.title, publication.description)
    retry_link = page.css("main a").find { |link| link.text == "Try again" }
    expect(retry_link["href"]).to eq(path)

    allow(Publication).to receive(:where).and_call_original
    get retry_link["href"]
    expect(response).to have_http_status(:ok)
    expect(page.at_css("main textarea").text).to eq(publication.description)
  end
end
