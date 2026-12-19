require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Text publications", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("news_writer") }
  let(:outsider) { create_channel_user("news_outsider") }
  let(:channel) { Channel.create!(owner: author, name: "River Watch", description: "Water updates", slug: "river-watch") }
  let(:other_channel) { Channel.create!(owner: author, name: "Hill Watch", description: "Trail updates", slug: "hill-watch") }
  let(:attempt_id) { SecureRandom.uuid }
  let(:attributes) { { channel_id: channel.id, attempt_id:, title: "River level", description: "Water is rising.\nStay on the path." } }

  def submit(attributes, **options)
    post create_publication_path, params: { publication: attributes, **options }
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def confirmation_token
    page.at_css("input[name=confirmation_token]")["value"]
  end

  def cancel_path
    page.css("main a").find { |link| link.text == "Cancel" }["href"]
  end

  def channel_select
    page.at_css("select[name='publication[channel_id]']")
  end

  it "offers the composer from a member's channel and only lists the account's memberships" do
    unjoined = Channel.create!(owner: outsider, name: "Unjoined channel", description: "Other updates", slug: "unjoined")
    channel
    other_channel
    cookies[:overwatch_access] = session_cookie_for(author)

    get channel_path(channel.slug)
    expect(page.at_css("a[href='#{new_publication_path(channel: channel.slug)}']")).to be_present

    get new_publication_path(channel: channel.slug)
    expect(response).to have_http_status(:ok)
    expect(page.at_css("label[for='#{channel_select['id']}']").text).to eq("Channel")
    expect(channel_select.key?("required")).to be(true)
    expect(channel_select.css("option").map { |option| [option["value"], option.text] }).to eq([
      ["", "Select a channel"], [other_channel.id.to_s, "Hill Watch (/hill-watch)"], [channel.id.to_s, "River Watch (/river-watch)"]
    ])
    expect(channel_select.at_css("option[selected]")["value"]).to eq(channel.id.to_s)
    expect(cancel_path).to eq(channel_path(channel.slug))
    expect(response.body).not_to include(unjoined.name)
    attempt = page.at_css("input[name='publication[attempt_id]']")["value"]
    get new_publication_path(channel: unjoined.slug)
    expect(page.at_css("input[name='publication[attempt_id]']")["value"]).not_to eq(attempt)
    expect(channel_select.at_css("option")["value"]).to eq("")
    expect(channel_select.at_css("option[selected]")).to be_nil
    expect(cancel_path).to eq(root_path)
  end

  it "selects the only membership when opening a new draft" do
    channel
    cookies[:overwatch_access] = session_cookie_for(author)

    get new_publication_path
    expect(page.at_css("input[type=hidden][name='publication[channel_id]']")["value"]).to eq(channel.id.to_s)
    expect(channel_select).to be_nil
    expect(page.css("main dl dd span").map(&:text)).to eq(["River Watch", "/river-watch"])
    expect(cancel_path).to eq(root_path)
  end

  it "requires an explicit channel choice when the draft's destination is unavailable to the current account" do
    replacement = Channel.create!(owner: outsider, name: "Other group", description: "Other news", slug: "other-group")
    cookies[:overwatch_access] = session_cookie_for(outsider)

    expect { submit(attributes) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:forbidden)
    expect(channel_select.css("option").map { |option| option["value"] }).to eq(["", replacement.id.to_s])
    expect(channel_select.at_css("option[selected]")).to be_nil
    expect(channel_select.key?("required")).to be(true)
    expect(channel_select["aria-invalid"]).to eq("true")
    expect(page.at_css("##{channel_select['aria-describedby']}").text).to include("Join the selected channel")
    expect(page.at_css("input[name='publication[attempt_id]']")["value"]).to eq(attempt_id)
    expect(page.at_css("input[name='publication[title]']")["value"]).to eq(attributes[:title])
    expect(page.at_css("textarea").text).to eq(attributes[:description])

    expect { submit(attributes.merge(channel_id: "")) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(channel_select.at_css("option[selected]")).to be_nil
    expect(channel_select["aria-describedby"]).to eq("channel-error")
    expect(page.at_css("#channel-error").text).to eq("Select a channel.")
    expect { submit(attributes.merge(channel_id: replacement.id)) }.to change(Publication, :count).by(1)
    expect(Publication.sole).to have_attributes(channel: replacement, attempt_id:)
  end

  it "requires a new choice after the original membership is removed while composing" do
    replacement = other_channel
    channel.channel_memberships.create!(user: outsider)
    replacement.channel_memberships.create!(user: outsider)
    cookies[:overwatch_access] = session_cookie_for(outsider)

    get new_publication_path(channel: channel.slug)
    expect(channel_select.at_css("option[selected]")["value"]).to eq(channel.id.to_s)
    channel.channel_memberships.find_by!(user: outsider).destroy!

    expect { submit(attributes, origin_channel: channel.slug) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:forbidden)
    expect(channel_select.css("option").map { |option| option["value"] }).to eq(["", replacement.id.to_s])
    expect(channel_select.at_css("option[selected]")).to be_nil
    expect(cancel_path).to eq(channel_path(channel.slug))
    expect { submit(attributes.merge(channel_id: replacement.id), origin_channel: channel.slug) }.to change(Publication, :count).by(1)
    expect(Publication.sole).to have_attributes(channel: replacement, author: outsider, attempt_id:)
  end

  it "shows a useful empty state to accounts without a membership" do
    cookies[:overwatch_access] = session_cookie_for(outsider)
    get new_publication_path
    expect(response.body).to include("Join or create a channel before publishing.")
    expect(page.at_css("form[action='#{create_publication_path}']")).to be_nil
    expect(page.at_css("main a[href='#{channels_path}']")).to be_present
    expect(page.at_css("main a[href='#{new_channel_path}']")).to be_present
  end

  it "requires a session to compose and publish" do
    get new_publication_path
    expect(response).to redirect_to(access_path)

    expect { submit(attributes) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:unauthorized)
  end

  [ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed].each do |connection_error|
    it "preserves the composition after #{connection_error.name.demodulize} during account lookup" do
      cookies[:overwatch_access] = session_cookie_for(author)
      allow(Session).to receive(:resume).and_raise(connection_error)

      expect { submit(attributes, origin_channel: channel.slug) }.not_to change(Publication, :count)
      expect(response).to have_http_status(:service_unavailable)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      expect(page.at_css("input[name='publication[title]']")["value"]).to eq(attributes[:title])
      expect(page.at_css("input[name='publication[channel_id]']")["value"]).to eq(channel.id.to_s)
      expect(page.at_css("input[name='publication[attempt_id]']")["value"]).to eq(attempt_id)
      expect(page.at_css("textarea").text).to eq(attributes[:description])
      expect(cancel_path).to eq(channel_path(channel.slug))

      allow(Session).to receive(:resume).and_call_original
      expect { submit(attributes, origin_channel: channel.slug) }.to change(Publication, :count).by(1)
      expect(response).to redirect_to(publication_path(Publication.sole))
    end
  end

  context "with browser forgery protection enabled" do
    around do |example|
      original = ApplicationController.allow_forgery_protection
      ApplicationController.allow_forgery_protection = true
      example.run
    ensure
      ApplicationController.allow_forgery_protection = original
    end

    let(:same_origin) { { "Origin" => "http://www.example.com" } }

    def form_token
      page.at_css("main input[name=authenticity_token]")["value"]
    end

    def enter_access_code(email)
      get access_path
      post access_path, params: { email:, authenticity_token: form_token }, headers: same_origin
      follow_redirect!
      otp = ActionMailer::Base.deliveries.last.body.decoded[/\b[0-9]{6}\b/]
      post verify_access_path, params: { otp:, authenticity_token: form_token }, headers: same_origin
    end

    it "keeps the composition through actual reauthentication and requires a fresh form token" do
      email = "renewal_writer@example.test"
      enter_access_code(email)
      follow_redirect!
      post onboarding_path, params: LegalAcceptance::CURRENT_VERSIONS.merge(
        username: "renewal_writer", age_confirmation: "yes", agreement: "yes", authenticity_token: form_token
      ), headers: same_origin
      writer = User.find_by!(username: "renewal_writer")
      channel.channel_memberships.create!(user: writer)

      get new_publication_path(channel: channel.slug)
      original_token = form_token
      origin = page.at_css("input[name=origin_channel]")["value"]

      travel 31.days do
        expect do
          post create_publication_path, params: { publication: attributes, authenticity_token: original_token, origin_channel: origin }, headers: same_origin
        end.not_to change(Publication, :count)
        expect(response).to have_http_status(:unauthorized)
        expect(page.at_css("textarea").text).to eq(attributes[:description])
        expect(page.at_css("input[type=hidden][name='publication[channel_id]']")["value"]).to eq(channel.id.to_s)
        expect(page.at_css("input[type=hidden][name='publication[attempt_id]']")["value"]).to eq(attempt_id)
        expect(cancel_path).to eq(channel_path(channel.slug))
        expect(page.at_css("input[name=origin_channel]")["value"]).to eq(origin)
        expired_session_token = form_token

        enter_access_code(email)
        expect(response).to redirect_to(member_path)

        expect do
          post create_publication_path, params: { publication: attributes, authenticity_token: expired_session_token, origin_channel: origin }, headers: same_origin
        end.not_to change(Publication, :count)
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.headers["Cache-Control"]).to eq("no-store")
        expect(page.at_css("[role=alert]").text).to include("Your session changed")
        expect(page.at_css("input[name='publication[title]']")["value"]).to eq(attributes[:title])
        expect(page.at_css("input[name='publication[attempt_id]']")["value"]).to eq(attempt_id)
        expect(page.at_css("textarea").text).to eq(attributes[:description])
        expect(cancel_path).to eq(channel_path(channel.slug))

        expect do
          post create_publication_path, params: { publication: attributes, authenticity_token: form_token }, headers: same_origin
        end.to change(Publication, :count).by(1)
        expect(response).to redirect_to(publication_path(Publication.sole))
        expect(Publication.sole.author).to eq(writer)
      end
    end

    it "neither publishes nor echoes the draft on a rejected cross-origin form" do
      cookies[:overwatch_access] = session_cookie_for(author)
      expect do
        post create_publication_path, params: { publication: attributes },
          headers: { "Origin" => "https://different.example.test" }
      end.not_to change(Publication, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).not_to include(attributes[:title])
    end

    [ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed].each do |connection_error|
      it "preserves a same-origin draft after #{connection_error.name.demodulize} with a stale form token" do
        cookies[:overwatch_access] = session_cookie_for(author)
        allow(Session).to receive(:resume).and_raise(connection_error)

        expect do
          post create_publication_path, params: { publication: attributes, origin_channel: channel.slug }, headers: same_origin
        end.not_to change(Publication, :count)
        expect(response).to have_http_status(:service_unavailable)
        expect(response.headers["Cache-Control"]).to eq("no-store")
        expect(page.at_css("textarea").text).to eq(attributes[:description])
        expect(page.at_css("input[name='publication[attempt_id]']")["value"]).to eq(attempt_id)
        expect(form_token).to be_present
        expect(cancel_path).to eq(channel_path(channel.slug))
      end
    end
  end

  it "rejects nonmembers and assigns the session account and server date" do
    cookies[:overwatch_access] = session_cookie_for(outsider)
    expect { submit(attributes.merge(author_id: author.id)) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:forbidden)
    expect(response.body).to include("Join the selected channel before publishing.")
    expect(page.at_css("textarea").text).to eq(attributes[:description])

    channel.channel_memberships.create!(user: outsider)
    travel_to Time.utc(2026, 12, 13, 10) do
      submit(attributes.merge(author_id: author.id, published_at: 2.days.ago, id: SecureRandom.uuid))
      original = Publication.sole
      expect(response).to redirect_to(publication_path(original))
      expect(original).to have_attributes(author: outsider, channel:, published_at: Time.current)
    end
  end

  it "keeps the attempt, channel and text after a validation error and allows correction" do
    other_channel
    cookies[:overwatch_access] = session_cookie_for(author)
    submit(attributes.merge(title: " " * 201))
    expect(response).to have_http_status(:unprocessable_content)
    expect(page.at_css("input[name='publication[attempt_id]']")["value"]).to eq(attempt_id)
    expect(page.at_css("input[name='publication[title]'][aria-invalid=true]")["value"]).to eq(" " * 201)
    expect(page.at_css("textarea").text).to eq(attributes[:description])
    expect(channel_select.at_css("option[selected]")["value"]).to eq(channel.id.to_s)

    expect { submit(attributes) }.to change(Publication, :count).by(1)
    expect(response).to redirect_to(publication_path(Publication.sole))
  end

  [ActiveRecord::LockWaitTimeout, ActiveRecord::ConnectionNotEstablished].each do |save_error|
    it "preserves the draft and allows retry after #{save_error.name.demodulize}" do
      cookies[:overwatch_access] = session_cookie_for(author)
      failed = false
      allow_any_instance_of(Publication).to receive(:save!).and_wrap_original do |save|
        if failed
          save.call
        else
          failed = true
          raise save_error
        end
      end

      expect { submit(attributes, origin_channel: channel.slug) }.not_to change(Publication, :count)
      expect(response).to have_http_status(:service_unavailable)
      expect(page.at_css("[role=alert]").text).to include("Try again.")
      expect(response.body).not_to include("Join or create a channel before publishing.")
      expect(page.at_css("textarea").text).to eq(attributes[:description])
      expect(page.at_css("input[name='publication[channel_id]']")["value"]).to eq(channel.id.to_s)
      expect(cancel_path).to eq(channel_path(channel.slug))
      expect { submit(attributes) }.to change(Publication, :count).by(1)
    end
  end

  it "replays the same attempt and rejects changed text or channel without overwriting" do
    cookies[:overwatch_access] = session_cookie_for(author)
    submit(attributes)
    original = Publication.sole
    timestamp = original.published_at

    travel 1.minute do
      expect { submit(attributes) }.not_to change(Publication, :count)
      expect(response).to redirect_to(publication_path(original))

      [attributes.merge(title: "Changed"), attributes.merge(channel_id: other_channel.id)].each do |change|
        expect { submit(change) }.not_to change(Publication, :count)
        expect(response).to have_http_status(:conflict)
        expect(page.at_css("[role=alert]").text).to include("already published different content")
      end
    end

    expect(original.reload).to have_attributes(title: attributes[:title], description: attributes[:description], channel:, published_at: timestamp)
    channel.channel_memberships.create!(user: outsider)
    cookies[:overwatch_access] = session_cookie_for(outsider)
    expect { submit(attributes) }.to change(Publication, :count).by(1)
  end

  it "replays the original creation after an edit without reverting the new text" do
    cookies[:overwatch_access] = session_cookie_for(author)
    submit(attributes)
    original = Publication.sole
    changes = { title: "Latest level", description: "Water is falling." }
    original.update!(changes)
    saved = original.reload.attributes

    expect { submit(attributes) }.not_to change(Publication, :count)
    expect(response).to redirect_to(publication_path(original))
    expect { submit(attributes.merge(changes)) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:conflict)
    expect(original.reload.attributes).to eq(saved)
  end

  it "never recreates a deleted publication or echoes its text on a repeated attempt" do
    cookies[:overwatch_access] = session_cookie_for(author)
    submit(attributes)
    original = Publication.sole
    original.update!(title: "Latest reading")
    original.destroy!

    [attributes, attributes.merge(title: "Another title", channel_id: other_channel.id)].each do |retry_fields|
      expect { submit(retry_fields) }.not_to change(Publication, :count)
      expect(response).to have_http_status(:gone)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      expect(response.body).not_to include(attributes[:title], attributes[:description], "Latest reading", attempt_id)
    end

    expect { submit(attributes.merge(attempt_id: SecureRandom.uuid)) }.to change(Publication, :count).by(1)
    channel.channel_memberships.create!(user: outsider)
    cookies[:overwatch_access] = session_cookie_for(outsider)
    expect { submit(attributes) }.to change(Publication, :count).by(1)
    expect(outsider.publications.sole.attempt_id).to eq(attempt_id)
  end

  it "protects an attempt written by an older process after the migration" do
    cookies[:overwatch_access] = session_cookie_for(author)
    original = Publication.new(attributes.merge(author:))
    Publication.insert!(attributes.merge(author_id: author.id, published_at: Time.current, content_digest: original.composition_digest))
    expect(PublicationAttempt.count).to eq(0)

    Publication.sole.destroy!
    expect { submit(attributes) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:gone)
  end

  it "lets the same attempt recover a publication when the commit acknowledgement is lost" do
    cookies[:overwatch_access] = session_cookie_for(author)
    lost_acknowledgement = true
    allow_any_instance_of(User).to receive(:with_lock).and_wrap_original do |lock, &operation|
      outcome = lock.call(&operation)
      if lost_acknowledgement
        lost_acknowledgement = false
        raise ActiveRecord::ConnectionFailed
      end
      outcome
    end

    expect { submit(attributes, origin_channel: channel.slug) }.to change(Publication, :count).by(1)
    expect(response).to have_http_status(:service_unavailable)
    expect(page.at_css("input[name='publication[attempt_id]']")["value"]).to eq(attempt_id)
    expect(page.at_css("textarea").text).to eq(attributes[:description])
    expect(cancel_path).to eq(channel_path(channel.slug))

    expect { submit(attributes, origin_channel: channel.slug) }.not_to change(Publication, :count)
    expect(response).to redirect_to(publication_path(Publication.sole))
  end

  it "requires fresh confirmation after text or channel changes and replays confirmed content" do
    other_channel
    cookies[:overwatch_access] = session_cookie_for(author)
    sensitive = attributes.merge(description: "Write to river@example.test.\nThen wait.")
    expect { submit(sensitive) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Recognizable email or phone information was detected")
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(page.at_css("textarea").text).to eq(sensitive[:description])
    first_token = confirmation_token

    expect { submit(sensitive, confirmation_token: first_token, origin_channel: "https://outside.example") }.not_to change(Publication, :count)
    expect(page.at_css("input[name=confirmed][required]:not([checked])")).to be_present
    expect(cancel_path).to eq(root_path)

    edited = sensitive.merge(title: "Updated river level")
    expect { submit(edited, confirmed: "yes", confirmation_token: first_token) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:unprocessable_content)
    second_token = confirmation_token

    moved = edited.merge(channel_id: other_channel.id)
    expect { submit(moved, confirmed: "yes", confirmation_token: second_token) }.not_to change(Publication, :count)
    expect(response).to have_http_status(:unprocessable_content)

    expect { submit(moved, confirmed: "yes", confirmation_token:) }.to change(Publication, :count).by(1)
    expect(response).to redirect_to(publication_path(Publication.sole))

    expect { submit(moved) }.not_to change(Publication, :count)
    expect(response).to redirect_to(publication_path(Publication.sole))
  end

  it "renders stable, escaped public detail and returns the same unavailable state for future and unknown IDs" do
    published_at = Time.utc(2026, 12, 13, 10)
    travel_to(published_at) do
      publication = Publication.create!(attributes.merge(author:, title: "River <updates>"))
      expect(publication_path(publication)).to eq("/events/#{publication.id}")
      get publication_path(publication)
      expect(response).to have_http_status(:ok)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      expect(page.at_css("h1").text).to eq("River <updates>")
      expect(page.at_css(".whitespace-pre-wrap").text).to eq(attributes[:description])
      expect(page.at_css("main a[href='#{channel_path(channel.slug)}']").text).to eq(channel.name)
      expect(page.at_css("time")["datetime"]).to eq(published_at.iso8601)
      expect(response.body).to include("@#{author.username}", "&lt;updates&gt;")
      expect(response.body).not_to include(author.email, author.email_key, attempt_id)

      Publication.where(id: publication.id).update_all(published_at: 1.minute.from_now)
      [publication.id, SecureRandom.uuid, "invalid"].each do |id|
        get publication_path(id)
        expect(response).to have_http_status(:not_found)
        expect(page.at_css("h1").text).to eq("Publication unavailable")
        expect(response.body).not_to include(publication.title, author.username)
      end

      cookies[:overwatch_access] = session_cookie_for(author)
      get publication_path(publication)
      expect(response).to have_http_status(:not_found)
    end
  end

  context "with concurrent submissions" do
    self.use_transactional_tests = false

    after do
      Publication.where(channel:).delete_all
      ChannelMembership.where(channel:).delete_all
      channel.destroy!
      author.destroy!
    end

    it "returns the same publication to both requests after lock contention" do
      payload = { publication: attributes }
      cookie = session_cookie_for(author)
      clients = Array.new(2) { open_session.tap { |client| client.cookies[:overwatch_access] = cookie } }
      pids = Queue.new
      workers = []

      author.with_lock do
        workers = clients.map do |client|
          Thread.new do
            User.with_connection do |connection|
              pids << Integer(connection.select_value("SELECT pg_backend_pid()"))
              client.post(create_publication_path, params: payload)
              [client.response.status, client.response.location]
            end
          end
        end

        Timeout.timeout(10) do
          active_pids = [pids.pop, pids.pop].join(", ")
          blocked_locks = <<~SQL
            SELECT count(*) FROM pg_stat_activity WHERE pid IN (#{active_pids})
              AND wait_event_type = 'Lock' AND query LIKE 'SELECT "users".%FOR UPDATE%'
          SQL
          User.with_connection do |connection|
            loop do
              connection.execute("SELECT pg_stat_clear_snapshot()")
              break if connection.select_value(blocked_locks) == 2
              sleep 0.01
            end
          end
        end
      end

      results = workers.map(&:value)
      expect(results.map(&:first)).to eq([303, 303])
      expect(results.map(&:last).uniq).to eq([publication_url(Publication.sole, host: "www.example.com")])
    ensure
      workers&.each(&:join)
    end
  end
end
