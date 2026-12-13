require "rails_helper"

RSpec.describe "Channel creation", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:fields) { { name: "River Watch", description: "Water news", slug: "river-watch" } }

  def register(username = "channel_reader")
    post access_path, params: { email: "#{username}@example.test" }
    otp = ActionMailer::Base.deliveries.last.body.decoded[/\b[0-9]{6}\b/]
    post verify_access_path, params: { otp: }
    post onboarding_path, params: LegalDocument.current_versions.merge(username:, age_confirmation: "yes", agreement: "yes")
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

    freeze_time do
      expect do
        post create_channel_path, params: { channel: fields.merge(owner_id: other.id, user_id: other.id, created_at: "2020-01-01") }
      end.to change(Channel, :count).by(1).and change(ChannelMembership, :count).by(1)
      channel = Channel.sole
      expect(channel).to have_attributes(**fields, owner: user, created_at: Time.current)
      expect(channel.channel_memberships.sole.user).to eq(user)
    end

    follow_redirect!
    expect(response.body).to include("Channel created.", "river-watch")
    expect(response.body).not_to include(user.email)
  end

  it "preserves fields after invalid and duplicate submissions without spending quota" do
    register

    post create_channel_path, params: { channel: fields.merge(slug: "Invalid") }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include('value="River Watch"', "Water news", 'value="Invalid"', 'aria-invalid="true"')

    post create_channel_path, params: { channel: fields }
    expect(response).to redirect_to(member_path)

    post create_channel_path, params: { channel: fields }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("This address is already used.", 'value="river-watch"')

    post create_channel_path, params: { channel: fields.merge(slug: "another-river") }
    expect(response).to redirect_to(member_path)

    expect do
      post create_channel_path, params: { channel: fields.merge(slug: "quota-river") }
    end.not_to change(ChannelMembership, :count)

    expect(response).to have_http_status(:too_many_requests)
    expect(response.body).to include("Monthly limit reached", 'value="quota-river"')
    expect(Nokogiri::HTML(response.body).at_css('input[type="submit"]')["disabled"]).to be_present
    expect(Channel.pluck(:slug)).to match_array(%w[river-watch another-river])
  end
end
