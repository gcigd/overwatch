require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Public publication feeds", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("feed_writer") }
  let(:channel) { Channel.create!(owner: author, name: "River Watch", description: "Water updates", slug: "river-watch") }
  let(:other_channel) { Channel.create!(owner: author, name: "Hill Watch", description: "Trail updates", slug: "hill-watch") }

  def publish(channel:, title:, description: "A <short> update.\nDetails follow.", **attributes)
    Publication.create!(author:, channel:, title:, description:, attempt_id: SecureRandom.uuid, **attributes)
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def listed_publications
    page.css("main article a[data-publication-card-target=permalink]").map { |link| link["href"] }
  end

  it "links visible publications from both feeds in descending date and ID order" do
    older = publish(channel:, title: "Yesterday")
    travel 1.day do
      high_id = publish(channel:, title: "River rising", id: "00000000-0000-4000-8000-000000000003")
      elsewhere = publish(channel: other_channel, title: "Trail open", id: "00000000-0000-4000-8000-000000000002")
      low_id = publish(channel:, title: "River bank", id: "00000000-0000-4000-8000-000000000001")

      get root_path
      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      expect(listed_publications).to eq([high_id, elsewhere, low_id, older].map { |record| publication_path(record) })
      first_card = page.at_css("main article")
      expect(first_card.at_css("h2").text).to eq("River rising")
      expect(first_card.at_css("a[href='#{channel_path(channel.slug)}']").text).to eq(channel.name)
      expect(first_card.at_css("a[aria-labelledby]")["aria-labelledby"].split).to eq([first_card.at_css("time")["id"], first_card.at_css("h2")["id"]])
      expect(first_card.css("a").map { |link| link["href"] }).to eq([channel_path(channel.slug), publication_path(high_id)])
      expect(first_card.text).to include("@#{author.username}", "A <short> update.\nDetails follow.", "UTC")
      expect(first_card.at_css("short")).to be_nil
      expect(response.body).not_to include(author.email, author.email_key)

      get channel_path(channel.slug)
      expect(response).to have_http_status(:ok)
      expect(listed_publications).to eq([high_id, low_id, older].map { |record| publication_path(record) })
      expect(page.css("main article h3").map(&:text)).to eq(["River rising", "River bank", "Yesterday"])

      get listed_publications.first
      expect(response).to have_http_status(:ok)
      expect(page.at_css("main h1").text).to eq("River rising")
      expect(page.at_css("main time")["datetime"]).to eq(first_card.at_css("time")["datetime"])
      expect(page.at_css("main time").text).to eq(first_card.at_css("time").text)
      expect(page.at_css("main a[href='#{channel_path(channel.slug)}']").text).to eq(channel.name)
    end
  end

  it "shows the last edit without moving the publication or replacing its original date link" do
    travel_to Time.utc(2026, 12, 17, 22) do
      story = publish(channel:, title: "Initial report")
      path = publication_path(story)
      travel 1.hour
      newer = publish(channel:, title: "Later report")
      travel 30.minutes
      newer.touch
      travel 30.minutes
      story.update!(title: "Corrected report")
      travel 1.day + 15.minutes
      story.update!(description: "Revised details")

      [root_path, channel_path(channel.slug)].each do |feed|
        get feed
        expect(listed_publications).to eq([publication_path(newer), path])
        first, second = page.css("main article")
        expect(first.text).not_to include("Edited")
        expect(second.text.squish).to include("Corrected report", "December 17, 2026 UTC · Edited", "Revised details")
        link = second.at_css("a[href='#{path}']")
        expect(link.text.squish).to eq("December 17, 2026")
        expect(link.at_css("time")["datetime"]).to eq(story.published_at.utc.iso8601)
        expect(second.css("time").size).to eq(1)
        expect(second.at_css("details")).to be_nil
      end

      get path
      article = page.at_css("main article")
      expect(article.text.squish).to include("Corrected report", "December 17, 2026 UTC · Edited", "Revised details")
      dates = article.css("time").map { |time| time["datetime"] }
      expect(dates).to eq([story.published_at.utc.iso8601, story.edited_at.utc.iso8601])
      expect(article.at_css("details summary").text.squish).to eq("· Edited")
      expect(article.at_css("details time").text).to eq("Last edited on December 19, 2026 at 00:15 UTC")
      expect(response.body).not_to include("Initial report", "December 18, 2026")
    end
  end

  it "retains the full text at the publication limits in both feeds and in the detail" do
    title = "T" * 200
    description = "First line.\n".ljust(10_000, "W")
    publication = publish(channel:, title:, description:)

    { root_path => "h2", channel_path(channel.slug) => "h3" }.each do |path, heading|
      get path
      expect(response).to have_http_status(:ok)
      article = page.at_css("main ol > li > article")
      expect(article.at_css(heading).text).to eq(title)
      expect(article.at_xpath("./p").text).to eq(description)
    end

    get publication_path(publication)
    expect(response).to have_http_status(:ok)
    expect(page.at_css("main h1").text).to eq(title)
    expect(page.css("main article p").map(&:text)).to include(description)
  end

  it "shares the detail publication-time boundary and shows empty feeds until it is reached" do
    publication = publish(channel:, title: "Future update")
    available_at = 1.minute.from_now.change(usec: 0)
    Publication.where(id: publication.id).update_all(published_at: available_at)

    paths = [root_path, channel_path(channel.slug)]
    paths.each do |path|
      get path
      expect(response).to have_http_status(:ok)
      expect(listed_publications).to be_empty
      expect(page.at_css("main").text).to include("No publications yet.")
      expect(page.css("main a[href='#{channels_path}']").map(&:text)).to include("Channels")
    end
    get publication_path(publication)
    expect(response).to have_http_status(:not_found)

    travel_to available_at do
      paths.each do |path|
        get path
        expect(listed_publications).to eq([publication_path(publication)])
      end
      get publication_path(publication)
      expect(response).to have_http_status(:ok)
    end
  end

  it "keeps a retryable failure distinct from an empty feed and recovers at the same URL" do
    publication = publish(channel:, title: "Visible update")

    [root_path, channel_path(channel.slug)].each do |path|
      allow(Publication).to receive(:recent_first).and_raise(ActiveRecord::StatementInvalid, "synthetic read error")
      get path
      expect(response).to have_http_status(:service_unavailable)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      expect(page.at_css("main [role=alert]").text).to include("Publications could not be loaded.")
      expect(response.body).not_to include("synthetic read error", "No publications yet.", publication.title)
      retry_link = page.at_css("main a[href='#{path}']")
      expect(retry_link.text).to eq("Try again")

      allow(Publication).to receive(:recent_first).and_call_original
      get retry_link["href"]
      expect(response).to have_http_status(:ok)
      expect(listed_publications).to eq([publication_path(publication)])
    end
  end

  it "paginates both feeds by their own date and ID boundary" do
    travel_to Time.current do
      here = Array.new(27) { |index| publish(channel:, title: "River update #{index}") }
      elsewhere = publish(channel: other_channel, title: "Hill update")
      expected = {
        root_path => (here + [elsewhere]).sort_by(&:id).reverse,
        channel_path(channel.slug) => here.sort_by(&:id).reverse
      }
      cursors = {}

      expected.each do |path, records|
        get path
        expect(listed_publications).to eq(records.first(25).map { |record| publication_path(record) })
        more = page.at_css("a[rel=next]")
        expect(more.text).to eq("More")
        cursors[path] = Rack::Utils.parse_query(URI(more["href"]).query).fetch("after")

        get more["href"]
        expect(response).to have_http_status(:ok)
        expect(listed_publications).to eq(records.drop(25).map { |record| publication_path(record) })
        expect(page.at_css("a[rel=next]")).to be_nil
      end

      get channel_path(channel.slug), params: { after: cursors.fetch(root_path) }
      expect(response).to have_http_status(:bad_request)
      get channel_path(other_channel.slug), params: { after: cursors.fetch(channel_path(channel.slug)) }
      expect(response).to have_http_status(:bad_request)
      get root_path, params: { after: { invalid: "cursor" } }
      expect(response).to have_http_status(:bad_request)
    end
  end

  it "renders the feed retry when the signed-in account cannot be loaded" do
    cookies[:overwatch_access] = session_cookie_for(author)
    allow_any_instance_of(Session).to receive(:user).and_raise(ActiveRecord::ConnectionNotEstablished)

    get root_path
    expect(response).to have_http_status(:service_unavailable)
    expect(page.at_css("main a[href='#{root_path}']").text).to eq("Try again")

    allow_any_instance_of(Session).to receive(:user).and_call_original
    get root_path
    expect(response).to have_http_status(:ok)
    expect(page.at_css("header a[href='#{member_path}']")).to be_present
  end

  it "retries a later channel page at the same position after the channel lookup fails" do
    26.times { |index| publish(channel:, title: "Update #{index}") }
    get channel_path(channel.slug)
    next_path = page.at_css("a[rel=next]")["href"]
    allow(Channel).to receive(:all).and_raise(ActiveRecord::ConnectionNotEstablished)

    get next_path
    expect(response).to have_http_status(:service_unavailable)
    retry_link = page.at_css("main a[href='#{next_path}']")
    expect(retry_link.text).to eq("Try again")
    expect(page.at_css("main a[href='#{channels_path}']").text).to eq("Back to channels")

    allow(Channel).to receive(:all).and_call_original
    get retry_link["href"]
    expect(response).to have_http_status(:ok)
    expect(listed_publications).to eq([publication_path(Publication.recent_first.last)])
  end

  it "offers a contextual retry when reading a public publication fails" do
    publication = publish(channel:, title: "Visible update")
    detail_path = publication_path(publication)
    allow(Publication).to receive(:where).with(hash_including(:published_at))
      .and_raise(ActiveRecord::ConnectionNotEstablished, "private diagnostic")

    get detail_path

    expect(response).to have_http_status(:service_unavailable)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(page.at_css("main a[href='#{detail_path}']").text).to eq("Try again")
    expect(response.body).not_to include("private diagnostic")
  end
end
