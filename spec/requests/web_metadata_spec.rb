require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Web identity and sharing", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:origin) { "https://lumetral.example" }
  let(:description) { "Preserve community memory through events shared with context." }
  let(:author) { create_channel_user("metadata_writer") }
  let(:channel) { Channel.create!(owner: author, name: "River Watch", description: "Water updates", slug: "river-watch") }
  let(:story) do
    Publication.create!(
      author:, channel:, published_at: Time.current, attempt_id: SecureRandom.uuid,
      title: 'River <levels> & "observations"',
      description: "Water.\n\tNotes <here> & \"quoted\". #{'🟢' * 205}"
    )
  end

  before do
    allow(Rails.configuration.x.lumetral).to receive(:public_origin).and_return(origin)
  end

  def head
    Nokogiri::HTML5(response.body).at_css("head")
  end

  def meta(attribute, value)
    head.at_css("meta[#{attribute}='#{value}']")&.[]("content")
  end

  def canonical
    head.at_css('link[rel="canonical"]')&.[]("href")
  end

  it "serves the brand and initial sharing metadata from the configured origin" do
    get root_path, params: { utm_source: "test" }, headers: { "X-Forwarded-Host" => "forwarded.example" }

    expect(response).to have_http_status(:ok)
    expect(head.at_css("title").text).to eq("Lumetral")
    expect(meta("name", "application-name")).to eq("Lumetral")
    expect(meta("name", "description")).to eq(description)
    expect(meta("name", "theme-color")).to eq("#FFFFFF")
    expect(meta("name", "robots")).to eq("index")
    expect(canonical).to eq("#{origin}/")
    expect(meta("property", "og:url")).to eq(canonical)
    expect(meta("property", "og:site_name")).to eq("Lumetral")
    expect(meta("property", "og:locale")).to eq("en_US")
    expect(meta("property", "og:image")).to eq("#{origin}/lumetral-social-r1.png")
    expect(meta("property", "og:image:width")).to eq("1200")
    expect(meta("property", "og:image:height")).to eq("630")
    expect(meta("name", "twitter:card")).to eq("summary_large_image")
    expect(meta("name", "twitter:description")).to eq(description)
    expect(head.css('link[rel="icon"]').map { |link| link["href"] }).to eq(
      %w[/overwatch-16-r1.png /overwatch-32-r1.png /overwatch-icon-r1.svg]
    )
    expect(head.at_css('link[rel="apple-touch-icon"]')["href"]).to eq("/overwatch-apple-r1.png")
    expect(head.at_css('link[rel="manifest"]')["href"]).to eq(pwa_manifest_path)
    logo = Nokogiri::HTML5(response.body).at_css("header a:has(img)")
    expect(logo.text.strip).to eq("Lumetral")
    icon = logo.at_css("img")
    expect(%w[src width height alt].map { |name| icon[name] }).to eq(
      ["/overwatch-mark.svg", "28", "28", ""]
    )
  end

  it "keeps tracking and access parameters out of the access preview" do
    get access_path, params: { returnTo: "/member", email: "private@example.test" }

    expect(response).to have_http_status(:ok)
    expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    expect(meta("name", "robots")).to eq("noindex")
    expect(meta("property", "og:title")).to eq("Sign in")
    expect(canonical).to eq("#{origin}/access")
    expect(head.to_html).not_to include("returnTo", "private@example.test")
  end

  it "shares only the current public publication with escaped, bounded text" do
    get publication_path(story), params: { from: "/member", utm_source: "preview" }

    excerpt = "#{story.description.gsub(/[[:space:]]+/, ' ')[0, 199]}…"
    title = "#{story.title} | Lumetral"
    expect(excerpt.length).to eq(200)
    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(meta("name", "robots")).to eq("noindex")
    expect(canonical).to eq("#{origin}#{publication_path(story)}")
    expect(head.at_css("title").text).to eq(title)
    expect(meta("property", "og:title")).to eq(title)
    expect(meta("name", "twitter:title")).to eq(title)
    expect(meta("name", "description")).to eq(excerpt)
    expect(meta("property", "og:description")).to eq(excerpt)
    expect(meta("name", "twitter:description")).to eq(excerpt)
    expect(meta("name", "twitter:image")).to eq("#{origin}/lumetral-social-r1.png")
    expect(head.to_html).not_to include(author.email, author.username, story.attempt_id)
  end

  it "refreshes the public preview at the same URL after an edit" do
    path = publication_path(story)
    get path
    expect(meta("property", "og:title")).to include("observations")
    expect(meta("name", "twitter:description")).to include("Water.")

    story.update!(title: "Revised <reading>", description: "New level.\nStay clear.")
    get path
    title = "Revised <reading> | Lumetral"
    excerpt = "New level. Stay clear."
    expect(canonical).to eq("#{origin}#{path}")
    expect(meta("property", "og:url")).to eq(canonical)
    expect(meta("property", "og:title")).to eq(title)
    expect(meta("name", "twitter:title")).to eq(title)
    expect(meta("property", "og:description")).to eq(excerpt)
    expect(meta("name", "twitter:description")).to eq(excerpt)
    expect(head.to_html).not_to include("observations", "Water.")

    allow(Rails.configuration.x.lumetral).to receive(:public_origin).and_return(nil)
    get path
    expect(head.at_css("title").text).to eq(title)
    expect(meta("name", "description")).to eq(excerpt)
    expect(canonical).to be_nil
    expect(head.css("meta[property^='og:'], meta[name^='twitter:']")).to be_empty
  end

  it "serves generic noindex metadata for a future or missing publication" do
    ids = [story.id, SecureRandom.uuid]
    travel_to(1.day.ago) do
      ids.each do |id|
        get publication_path(id)

        expect(response).to have_http_status(:not_found)
        expect(meta("name", "robots")).to eq("noindex")
        expect(meta("name", "description")).to eq(description)
        expect(canonical).to be_nil
        expect(meta("property", "og:title")).to be_nil
        expect(head.to_html).not_to include("observations")
      end
    end
  end

  it "suppresses share previews on read failures and sends noindex on private redirects" do
    path = publication_path(story)
    allow(Publication).to receive(:where).with(hash_including(:published_at))
      .and_raise(ActiveRecord::ConnectionNotEstablished, "private diagnostic")

    get path
    expect(response).to have_http_status(:service_unavailable)
    expect(meta("name", "robots")).to eq("noindex")
    expect(canonical).to be_nil
    expect(meta("property", "og:image")).to be_nil
    expect(head.to_html).not_to include("private diagnostic", "observations")

    allow(Publication).to receive(:where).and_call_original
    allow(Publication).to receive(:recent_first).and_raise(ActiveRecord::ConnectionNotEstablished)
    get root_path
    expect(response).to have_http_status(:service_unavailable)
    expect(meta("name", "robots")).to eq("noindex")
    expect(canonical).to be_nil
    expect(meta("property", "og:image")).to be_nil

    [member_path, onboarding_path, new_publication_path, new_channel_path].each do |path|
      get path
      expect(response).to have_http_status(:redirect)
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end
  end

  it "omits absolute tags when the origin is missing or invalid" do
    [nil, "https://lumetral.example/", "https://lumetral.example/base", "http://lumetral.example",
     "https://name@lumetral.example", "https://lumetral.example?query=yes"].each do |invalid|
      allow(Rails.configuration.x.lumetral).to receive(:public_origin).and_return(invalid)
      get root_path

      expect(canonical).to be_nil
      expect(meta("property", "og:image")).to be_nil
      expect(meta("name", "description")).to eq(description)
    end
  end

  it "serves the manifest and lets crawlers discover noindex directives" do
    get pwa_manifest_path

    expect(response.media_type).to eq("application/manifest+json")
    expect(response.headers["Content-Language"]).to eq("en")
    expect(JSON.parse(response.body)).to eq({
      "name" => "Lumetral", "short_name" => "Lumetral", "lang" => "en", "dir" => "ltr",
      "id" => "/", "start_url" => "/", "scope" => "/", "display" => "standalone",
      "theme_color" => "#FFFFFF", "background_color" => "#F9FAFB", "description" => description,
      "icons" => [192, 512].map do |size|
        { "src" => "/overwatch-#{size}-r1.png", "sizes" => "#{size}x#{size}", "type" => "image/png", "purpose" => "any" }
      end
    })

    get "/robots.txt"
    expect(response.body).to eq("User-agent: *\nAllow: /\n")
  end
end
