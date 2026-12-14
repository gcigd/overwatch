require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Channel discovery and membership", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:owner) { create_channel_user("discovery_owner") }
  let(:reader) { create_channel_user("discovery_reader") }
  let(:channel) { Channel.create!(owner:, name: "River Watch", description: "Water <updates>", slug: "river-watch") }

  def session_cookie_for(user)
    jar = ActionDispatch::Request.new(Rails.application.env_config).cookie_jar
    jar.encrypted[:overwatch_access] = Session.issue!(user)
    jar[:overwatch_access]
  end

  def submit_access_code(email)
    post access_path, params: { email: }
    code = ActionMailer::Base.deliveries.last.body.decoded[/\b[0-9]{6}\b/]
    post verify_access_path, params: { otp: code }
  end

  it "shows an empty directory to a guest" do
    get channels_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("No channels yet")
    expect(response.body).not_to include("Create channel", "Create a channel to get started.")
  end

  it "offers channel creation to a signed-in account" do
    cookies[:overwatch_access] = session_cookie_for(reader)
    get channels_path

    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("main a[href='#{new_channel_path}']").text).to eq("Create channel")
    expect(page.at_css("main").text).to include("Create a channel to get started.")
    expect(response.headers["Cache-Control"]).to eq("no-store")
  end

  it "lists public names, descriptions and addresses, including the creation route's valid slugs" do
    first = Channel.create!(owner:, name: "First channel", description: "Older updates", slug: "new")
    travel 1.second do
      second = Channel.create!(owner:, name: "Second channel", description: "Newer <updates>", slug: "create")
      get channels_path
      page = Nokogiri::HTML(response.body)
      links = page.css("main li a")
      expect(response).to have_http_status(:ok)
      expect(links.map { |link| link["href"] }).to eq([channel_path(second.slug), channel_path(first.slug)])
      expect(links.first.text.squish).to include("Second channel", "Newer <updates>")
      expect(links.first.at_css("updates")).to be_nil
      expect(response.body).not_to include(owner.email, owner.email_key, owner.username)
      expect(page.at_css("main a[href='#{new_channel_path}']")).to be_nil

      [first, second].each do |record|
        get channel_path(record.slug)
        expect(response).to have_http_status(:ok)
        expect(Nokogiri::HTML(response.body).at_css("h1").text).to eq(record.name)
      end
    end
  end

  it "shows only public details and the empty publications state to a guest" do
    other_member = create_channel_user("private_member")
    channel.channel_memberships.create!(user: other_member)

    get channel_path(channel.slug)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(channel.name, "&lt;updates&gt;", "@#{owner.username}", "No publications yet.")
    expect(response.body).to include(access_path(channel: channel.slug), "Sign in to join")
    expect(response.body).not_to include(owner.email, owner.email_key, other_member.username, "You are a member.")
    expect(response.headers["Cache-Control"]).to eq("no-store")
  end

  it "keeps the public views available when access is locally disabled" do
    allow(Rails.configuration.x.lumetral).to receive(:participation_open).and_return(false)
    get channels_path
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("Create channel")

    get channel_path(channel.slug)
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("Sign in to join", "Join channel")
  end

  it "returns not found for a missing channel" do
    get channel_path("unlisted-channel")
    expect(response).to have_http_status(:not_found)
    page = Nokogiri::HTML5(response.body)
    expect(page.at_css("main h1").text).to eq("Channel unavailable")
    expect(page.at_css("main a")["href"]).to eq(channels_path)

    cookies[:overwatch_access] = session_cookie_for(reader)
    expect { post join_channel_path("unlisted-channel") }.not_to change(ChannelMembership, :count)
    expect(response).to have_http_status(:not_found)
  end

  it "paginates the directory by newest date and ascending ID for ties" do
    now = Time.current.change(usec: 0)
    records = 27.times.map do |index|
      { owner_id: owner.id, name: "Channel #{index}", description: "Public description",
        slug: "listed-#{index}", created_at: index < 26 ? now : now - 1.second, updated_at: now }
    end
    Channel.insert_all!(records)

    get channels_path
    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML5(response.body)
    expect(page.css("main li a").map { |link| link["href"] })
      .to eq(records.first(25).map { |record| channel_path(record.fetch(:slug)) })
    more = page.at_css("a[rel=next]")
    expect(more.text).to eq("More")

    get more["href"]
    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML5(response.body)
    expect(page.css("main li a").map { |link| link["href"] })
      .to eq(records.drop(25).map { |record| channel_path(record.fetch(:slug)) })
    expect(page.at_css("a[rel=next]")).to be_nil
  end

  it "shows a retry for the current channel read when PostgreSQL is unavailable" do
    slug = channel.slug
    allow(Channel).to receive(:all).and_raise(ActiveRecord::ConnectionNotEstablished, "private diagnostic")

    [channels_path, channel_path(slug)].each do |path|
      get path
      expect(response).to have_http_status(:service_unavailable)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      expect(response.body).not_to include("private diagnostic")
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("main a[href='#{path}']").text).to eq("Try again")
    end
  end

  it "rejects anonymous and expired sessions and preserves the channel destination" do
    join_path = join_channel_path(channel.slug)
    destination = access_path(channel: channel.slug)
    expect { post join_path, params: { user_id: reader.id } }.not_to change(ChannelMembership, :count)
    expect(response).to redirect_to(destination)

    cookies[:overwatch_access] = session_cookie_for(reader)
    travel 31.days do
      expect { post join_path }.not_to change(ChannelMembership, :count)
      expect(response).to redirect_to(destination)
    end
  end

  it "takes the joining account from the session and shows membership after repeated requests" do
    cookies[:overwatch_access] = session_cookie_for(reader)
    get channel_path(channel.slug)
    expect(response.body).to include("Join channel")
    expect(response.body).not_to include("You are a member.")

    expect do
      2.times do
        post join_channel_path(channel.slug), params: { user_id: owner.id }
        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(channel_path(channel.slug))
      end
    end.to change { channel.channel_memberships.where(user: reader).count }.from(0).to(1)

    follow_redirect!
    expect(response.body).to include("You are a member.")
    expect(response.body).not_to include("Join channel", reader.email, reader.username)
    expect(response.headers["Cache-Control"]).to eq("no-store")
  end

  it "keeps the join available after temporary lock contention" do
    cookies[:overwatch_access] = session_cookie_for(reader)
    join_path = join_channel_path(channel.slug)
    allow_any_instance_of(ChannelMembership).to receive(:save!).and_wrap_original do |save, **options|
      if @join_blocked
        save.call(**options)
      else
        @join_blocked = true
        raise ActiveRecord::LockWaitTimeout
      end
    end

    expect { post join_path }.not_to change(ChannelMembership, :count)
    expect(response).to have_http_status(:service_unavailable)
    form = Nokogiri::HTML(response.body).at_css("form[action='#{join_path}']")
    expect(form.at_css("[role=alert]").text).to include("Try again")
    expect(form.at_css("input[type=submit]")["disabled"]).to be_nil

    expect { post join_path }.to change(ChannelMembership, :count).by(1)
    expect(response).to redirect_to(channel_path(channel.slug))
  end

  it "returns to the channel after registering and signing in through the invitation to join" do
    get access_path(channel: channel.slug)
    email = "new_discovery_reader@example.test"
    submit_access_code(email)
    expect(response).to redirect_to(onboarding_path)

    post onboarding_path, params: LegalAcceptance::CURRENT_VERSIONS.merge(
      username: "new_discovery_reader", age_confirmation: "yes", agreement: "yes"
    )
    expect(response).to redirect_to(channel_path(channel.slug))
    follow_redirect!
    expect(response.body).to include("Join channel")
    delete session_path

    travel 61.seconds do
      get access_path(channel: channel.slug)
      submit_access_code(email)
      expect(response).to redirect_to(channel_path(channel.slug))
    end
  end

  it "limits the access destination to a channel slug" do
    get access_path(channel: "https://example.test/")
    submit_access_code("no_redirect@example.test")
    post onboarding_path, params: LegalAcceptance::CURRENT_VERSIONS.merge(
      username: "no_redirect", age_confirmation: "yes", agreement: "yes"
    )
    expect(response).to redirect_to(member_path)
  end

  context "with simultaneous requests" do
    self.use_transactional_tests = false

    after do
      ChannelMembership.where(channel:).delete_all
      channel.destroy!
      reader.destroy!
      owner.destroy!
    end

    it "commits one new membership when both requests reach the insert concurrently" do
      join_path = join_channel_path(channel.slug)
      cookie = session_cookie_for(reader)
      clients = Array.new(2) { open_session.tap { |client| client.cookies[:overwatch_access] = cookie } }
      pids = Queue.new
      workers = []

      ChannelMembership.transaction do
        channel.channel_memberships.create!(user: reader)
        workers = clients.map do |client|
          Thread.new do
            ChannelMembership.with_connection do |connection|
              pids << Integer(connection.select_value("SELECT pg_backend_pid()"))
              client.post(join_path)
            end
          end
        end

        Timeout.timeout(10) do
          active_pids = [pids.pop, pids.pop].join(", ")
          blocked_inserts = <<~SQL
            SELECT count(*) FROM pg_stat_activity WHERE pid IN (#{active_pids})
              AND wait_event_type = 'Lock' AND query LIKE 'INSERT INTO "channel_memberships"%'
          SQL
          # PostgreSQL caches activity snapshots inside the blocking transaction.
          ChannelMembership.with_connection do |connection|
            loop do
              connection.execute("SELECT pg_stat_clear_snapshot()")
              break if connection.select_value(blocked_inserts) == 2

              sleep 0.01
            end
          end
        end

        raise ActiveRecord::Rollback
      end

      expect(workers.map(&:value)).to eq([303, 303])
      expect(channel.channel_memberships.where(user: reader).count).to eq(1)
      expect(channel.channel_memberships.count).to eq(2)
    ensure
      workers&.each(&:join)
    end
  end
end
