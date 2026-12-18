require "rails_helper"

RSpec.describe "Channel creation", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:fields) { { name: "River Watch", description: "Water news", slug: "river-watch" } }

  def register(username = "channel_reader")
    post access_path, params: { email: "#{username}@example.test" }
    otp = ActionMailer::Base.deliveries.last.body.decoded[/\b[0-9]{6}\b/]
    post verify_access_path, params: { otp: }
    post onboarding_path, params: LegalAcceptance::CURRENT_VERSIONS.merge(username:, age_confirmation: "yes", agreement: "yes")
    expect(response).to redirect_to(member_path)
    User.find_by!(username:)
  end

  it "requires a current session for both form and submission" do
    get new_channel_path
    expect(response).to redirect_to(access_path)

    expect { post create_channel_path, params: { channel: fields } }.not_to change(Channel, :count)
    expect(response).to redirect_to(access_path)

    register
    travel 31.days
    expect { post create_channel_path, params: { channel: fields } }.not_to change(Channel, :count)
    expect(response).to redirect_to(access_path)
  end

  it "creates through the member entry point and derives ownership, membership and time on the server" do
    other = register("other_reader")
    delete session_path
    user = register

    get member_path
    expect(response.body).to include(new_channel_path)
    get new_channel_path
    expect(response).to have_http_status(:ok)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(Nokogiri::HTML5(response.body).at_css("main a[href='#{channels_path}']").text).to eq("Cancel")

    freeze_time do
      expect do
        post create_channel_path, params: { channel: fields.merge(owner_id: other.id, user_id: other.id, created_at: "2020-01-01") }
      end.to change(Channel, :count).by(1).and change(ChannelMembership, :count).by(1)
      channel = Channel.sole
      expect(channel).to have_attributes(**fields, owner: user, created_at: Time.current)
      expect(channel.channel_memberships.sole.user).to eq(user)
    end

    expect(response).to redirect_to(channel_path("river-watch"))
    follow_redirect!
    expect(response.body).to include("Channel created.", "river-watch")
    expect(response.body).not_to include(user.email)
    get channel_path("river-watch")
    expect(response.body).not_to include("Channel created.")
  end

  it "preserves fields after invalid and duplicate submissions without spending quota" do
    register

    post create_channel_path, params: { channel: fields.merge(slug: "Invalid") }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include('value="River Watch"', "Water news", 'value="Invalid"', 'aria-invalid="true"')

    post create_channel_path, params: { channel: fields }
    expect(response).to redirect_to(channel_path("river-watch"))

    post create_channel_path, params: { channel: fields }
    expect(response).to have_http_status(:unprocessable_content)
    page = Nokogiri::HTML5(response.body)
    expect(page.at_css("input[name='channel[name]']")["value"]).to eq(fields[:name])
    expect(page.at_css("input[name='channel[slug]']")["value"]).to eq(fields[:slug])
    expect(page.at_css("textarea[name='channel[description]']").text).to eq(fields[:description])
    expect(page.at_css("#slug-error").text).to include("This address is already used.")

    post create_channel_path, params: { channel: fields.merge(slug: "another-river") }
    expect(response).to redirect_to(channel_path("another-river"))

    expect do
      post create_channel_path, params: { channel: fields.merge(slug: "quota-river") }
    end.not_to change(ChannelMembership, :count)

    expect(response).to have_http_status(:too_many_requests)
    expect(response.body).to include("Monthly limit reached", 'value="quota-river"')
    expect(Nokogiri::HTML(response.body).at_css('input[type="submit"]')["disabled"]).to be_present
    expect(Channel.pluck(:slug)).to match_array(%w[river-watch another-river])
  end

  it "retries a rolled-back owner membership without consuming the last quota slot" do
    author = register
    Channel.create!(owner: author, **fields.merge(slug: "first-river"))
    blocked = true
    allow(Channel).to receive(:new).and_wrap_original do |build, *args, **kwargs|
      candidate = build.call(*args, **kwargs)
      if blocked
        membership = ChannelMembership.new(user: author)
        allow(candidate.channel_memberships).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(membership))
      end
      candidate
    end

    expect do
      post create_channel_path, params: { channel: fields }
    end.not_to change(Channel, :count)
    expect(response).to have_http_status(:service_unavailable)
    expect(response.body).to include("Your fields are preserved", 'value="River Watch"', "Water news", 'value="river-watch"')
    expect(author.channel_memberships.count).to eq(1)

    blocked = false
    expect { post create_channel_path, params: { channel: fields } }.to change(ChannelMembership, :count).by(1)
    expect(response).to redirect_to(channel_path("river-watch"))
    expect(author.owned_channels.count).to eq(2)
  end

  [ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed].each do |connection_error|
    it "renders the retry form after #{connection_error.name.demodulize} during account lookup" do
      register
      allow(Session).to receive(:resume).and_raise(connection_error)

      expect { post create_channel_path, params: { channel: fields } }.not_to change(Channel, :count)
      expect(response).to have_http_status(:service_unavailable)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      page = Nokogiri::HTML5(response.body)
      expect(page.at_css("main [role=alert]").text).to include("Your fields are preserved")
      expect(page.at_css("input[name='channel[name]']")["value"]).to eq(fields[:name])
      expect(page.at_css("input[name='channel[slug]']")["value"]).to eq(fields[:slug])
      expect(page.at_css("textarea[name='channel[description]']").text).to eq(fields[:description])

      allow(Session).to receive(:resume).and_call_original
      expect { post create_channel_path, params: { channel: fields } }.to change(Channel, :count).by(1)
      expect(response).to redirect_to(channel_path("river-watch"))
    end
  end
end
