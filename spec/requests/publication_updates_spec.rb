require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Saving publication edits", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("edit_author") }
  let(:owner) { create_channel_user("edit_owner") }
  let(:channel) { Channel.create!(owner:, name: "River Watch", description: "Water updates", slug: "river-watch") }
  let(:publication) do
    channel.channel_memberships.create!(user: author)
    Publication.create!(author:, channel:, title: "Original report", description: "Low water.", attempt_id: SecureRandom.uuid)
  end
  let(:draft) { { title: "Updated report", description: "Higher water.\nStay clear." } }
  let(:path) { publication_path(publication) }
  let(:token) { open_editor }

  before { cookies[:overwatch_access] = session_cookie_for(author) }

  def page
    Nokogiri::HTML5(response.body)
  end

  def hidden(name)
    page.at_css("main input[type=hidden][name='#{name}']")["value"]
  end

  def open_editor
    get edit_publication_path(publication)
    expect(response).to have_http_status(:ok)
    hidden("edit_token")
  end

  def submit(fields = draft, edit_token: token, **options)
    patch path, params: { publication: fields, edit_token:, **options }
  end

  def expect_draft(fields = draft, edit_token: token)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(page.at_css("main input[name='publication[title]']")["value"]).to eq(fields[:title])
    expect(page.at_css("main textarea[name='publication[description]']").text).to eq(fields[:description])
    expect(hidden("edit_token")).to eq(edit_token)
  end

  it "saves only text at the exact Unicode limits, even after leaving the channel" do
    token
    form = page.at_css("main form")
    expect(form["action"]).to eq(path)
    expect(hidden("_method")).to eq("patch")
    expect(form.at_css("input[type=submit]")["value"]).to eq("Save changes")
    channel.channel_memberships.find_by!(user: author).destroy!
    original = publication.reload.attributes.except("title", "description", "updated_at", "lock_version", "edited_at")
    text = { title: "🏞" * 200, description: "á" * 10_000 }
    submit(text.merge(author_id: owner.id, channel_id: 0, id: SecureRandom.uuid, published_at: 1.year.ago,
      attempt_id: SecureRandom.uuid, content_digest: "fake", lock_version: 45, edited_at: 1.year.ago))

    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(path)
    expect(publication.reload.attributes).to include(original)
    expect(publication).to have_attributes(**text, lock_version: 1)
    expect(publication.edited_at).to be_present
    follow_redirect!
    expect(page.at_css("main h1").text).to eq(text[:title])
  end

  it "leaves all publication attributes untouched when normalized text is unchanged" do
    publication.update!(description: "Line one\nLine two")
    original = publication.reload.attributes
    submit({ title: publication.title, description: "Line one\r\nLine two" })
    expect(response).to redirect_to(path)
    expect(publication.reload.attributes).to eq(original)
  end

  it "neither adds nor refreshes the public edit marker on an unchanged submission" do
    original = { title: publication.title, description: publication.description }
    submit(original)
    expect(response).to redirect_to(path)
    follow_redirect!
    expect(page.at_css("main article").text).not_to include("Edited")

    changed = original.merge(title: "New reading")
    submit(changed, edit_token: open_editor)
    expect(response).to redirect_to(path)
    follow_redirect!
    edited_at = publication.reload.edited_at.utc.iso8601
    expect(page.at_css("main details time")["datetime"]).to eq(edited_at)

    travel 1.hour do
      submit(changed, edit_token: open_editor)
      expect(response).to redirect_to(path)
      follow_redirect!
      expect(page.css("main details time").map { |time| time["datetime"] }).to eq([edited_at])
    end
  end

  it "rejects empty, omitted, oversized and invalid text and accepts a corrected draft" do
    original = publication.reload.attributes
    [{ title: " ", description: "" }, { title: "x" * 201, description: "y" * 10_001 }].each do |invalid|
      submit(invalid)
      expect(response).to have_http_status(:unprocessable_content)
      expect_draft(invalid)
      expect(page.css("[aria-invalid=true]").size).to eq(2)
    end
    [draft.except(:title), draft.except(:description), draft.merge(title: "before\0after")].each do |invalid|
      submit(invalid)
      expect(response).to have_http_status(:unprocessable_content)
    end
    expect(publication.reload.attributes).to eq(original)
    expect(publication.edit_attempts).to be_empty
    submit
    expect(response).to redirect_to(path)
  end

  it "requires an unmodified form for the right publication, even for the same author" do
    other = Publication.create!(author:, channel:, attempt_id: SecureRandom.uuid, title: "Other", description: "Unrelated")
    patch publication_path(other), params: { edit_token: token, publication: draft, id: publication.id }
    expect(response).to have_http_status(:not_found)
    expect(other.reload.lock_version).to eq(0)
    [nil, "#{token}x", "invalid", ["not a token"]].each do |invalid|
      submit(edit_token: invalid)
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include(publication.description, draft[:title])
    end
    expect(publication.reload.lock_version).to eq(0)
  end

  it "reauthorizes each submission after account changes, session expiry and loss of access" do
    token
    member = create_channel_user("edit_member")
    channel.channel_memberships.create!(user: member)
    [member, owner, nil].each do |user|
      cookies[:overwatch_access] = user && session_cookie_for(user)
      submit
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include(publication.title, draft[:title], author.email)
    end
    cookies[:overwatch_access] = session_cookie_for(author)
    travel Session::LIFETIME + 1.second do
      submit
      expect(response).to have_http_status(:not_found)
    end
    travel_to(publication.published_at - 1.minute) do
      submit
      expect(response).to have_http_status(:not_found)
    end
    expect(publication.reload.lock_version).to eq(0)
    expect(publication.edit_attempts).to be_empty
  end

  it "preserves a stale tab's draft without upgrading its version or overwriting the winner" do
    first = open_editor
    second = open_editor
    submit(draft, edit_token: first)
    original = publication.reload.attributes
    stale = draft.merge(title: "Second tab")
    submit(stale.merge(lock_version: 1), edit_token: second)
    expect(response).to have_http_status(:conflict)
    expect_draft(stale, edit_token: second)
    link = page.at_css("[role=alert] a[target=_blank]")
    expect(link["href"]).to eq(edit_publication_path(publication))
    expect(page.at_css("main input[type=submit][disabled]")).to be_present
    submit(stale, edit_token: hidden("edit_token"))
    expect(response).to have_http_status(:conflict)
    expect(publication.reload.attributes).to eq(original)
    get link["href"]
    expect(page.at_css("main input[type=text]")["value"]).to eq(draft[:title])
  end

  it "recognizes exact retries even after a later edit and rejects reuse with changed text" do
    submit
    expect(response).to redirect_to(path)
    first = publication.reload.attributes
    submit
    expect(response).to redirect_to(path)
    expect(publication.reload.attributes).to eq(first)
    submit(draft.merge(title: "Revised"), edit_token: open_editor)
    latest = publication.reload.attributes
    expect(publication.lock_version).to eq(2)
    submit
    expect(response).to redirect_to(path)
    submit(draft.merge(title: "Changed retry"))
    expect(response).to have_http_status(:conflict)
    expect(publication.reload.attributes).to eq(latest)
    expect(publication.edit_attempts.count).to eq(2)
  end

  it "never restores a removed publication from a successful or an outstanding form" do
    outstanding = open_editor
    submit
    expect(publication.edit_attempts.count).to eq(1)
    publication.reload.destroy!
    [token, outstanding].each do |edit_token|
      submit(edit_token:)
      expect(response).to have_http_status(:not_found)
      expect(response.body).not_to include(draft[:title])
    end
    expect(Publication.exists?(publication.id)).to be(false)
    expect(PublicationEditAttempt.exists?(publication_id: publication.id)).to be(false)
    expect(PublicationAttempt.exists?(attempt_id: publication.attempt_id)).to be(true)
  end

  it "requires explicit confirmation for the exact text and a fresh warning after changes or expiry" do
    sensitive = draft.merge(description: "Reach river@example.test")
    submit(sensitive)
    expect(response).to have_http_status(:unprocessable_content)
    expect_draft(sensitive)
    expect(page.at_css("[role=alert]").text).to include("Review the information before saving")
    expect(page.at_css("input[name=confirmed][required]:not([checked])")).to be_present
    warning = hidden("confirmation_token")
    submit(sensitive, confirmation_token: warning)
    expect(response).to have_http_status(:unprocessable_content)
    submit(sensitive, confirmed: "yes", confirmation_token: "tampered")
    expect(response).to have_http_status(:unprocessable_content)

    changed = sensitive.merge(title: "New title")
    submit(changed, confirmed: "yes", confirmation_token: warning)
    expect(response).to have_http_status(:unprocessable_content)
    expect_draft(changed)
    next_warning = hidden("confirmation_token")
    travel 11.minutes do
      submit(changed, confirmed: "yes", confirmation_token: next_warning)
      expect(response).to have_http_status(:unprocessable_content)
      expect(publication.reload.lock_version).to eq(0)
      expect(publication.edit_attempts).to be_empty
      submit(changed, confirmed: "yes", confirmation_token: hidden("confirmation_token"))
      expect(response).to redirect_to(path)
      expect(publication.reload).to have_attributes(**changed, lock_version: 1)
    end
  end

  it "rejects confirmation from creation, another publication or a previous version" do
    phone = draft.merge(title: "Call (202) 555-0199")
    creation = Publication.new(phone.merge(author:, channel:, attempt_id: publication.attempt_id))
    submit(phone, confirmed: "yes", confirmation_token: PublicationContactWarning.issue(creation))
    expect(response).to have_http_status(:unprocessable_content)
    warning = hidden("confirmation_token")
    other = Publication.create!(author:, channel:, attempt_id: SecureRandom.uuid, title: "Other", description: "Another report")
    get edit_publication_path(other)
    patch publication_path(other), params: { publication: phone, edit_token: hidden("edit_token"),
      confirmed: "yes", confirmation_token: warning }
    expect(response).to have_http_status(:unprocessable_content)
    expect(other.reload.lock_version).to eq(0)

    publication.update!(title: "Changed between attempts")
    submit(phone, confirmed: "yes", confirmation_token: warning)
    expect(response).to have_http_status(:conflict)
    submit(phone, edit_token: open_editor, confirmed: "yes", confirmation_token: warning)
    expect(response).to have_http_status(:unprocessable_content)
    expect(publication.reload.title).to eq("Changed between attempts")
  end

  it "saves a corrected draft after contact information is removed" do
    submit(draft.merge(title: "Email river@example.test"))
    expect(response).to have_http_status(:unprocessable_content)
    submit
    expect(response).to redirect_to(path)
    expect(publication.reload).to have_attributes(**draft)
  end

  it "retains only submitted values on a failed account lookup and retries with the original form" do
    token
    allow(Session).to receive(:resume).and_raise(ActiveRecord::ConnectionNotEstablished)
    submit
    expect(response).to have_http_status(:service_unavailable)
    expect_draft
    expect(response.body).not_to include(publication.title, channel.name)

    allow(Session).to receive(:resume).and_call_original
    submit(edit_token: hidden("edit_token"))
    expect(response).to redirect_to(path)
    expect(publication.reload.lock_version).to eq(1)
  end

  it "rolls back the edit if recording its attempt fails and lets the author retry" do
    token
    allow_any_instance_of(PublicationEditAttempt).to receive(:save!).and_raise(ActiveRecord::LockWaitTimeout)
    submit
    expect(response).to have_http_status(:service_unavailable)
    expect(page.at_css("[role=alert]").text).to include("Try again")
    expect_draft
    expect(publication.reload.lock_version).to eq(0)
    expect(publication.edit_attempts).to be_empty

    allow_any_instance_of(PublicationEditAttempt).to receive(:save!).and_call_original
    submit(edit_token: hidden("edit_token"))
    expect(response).to redirect_to(path)
    expect(publication.reload.lock_version).to eq(1)
  end

  it "recovers a lost commit acknowledgement without counting a second edit" do
    token
    allow(Publication).to receive(:transaction).and_wrap_original do |transaction, *args, &block|
      transaction.call(*args, &block)
      raise ActiveRecord::ConnectionFailed
    end
    submit
    expect(response).to have_http_status(:service_unavailable)
    expect_draft
    saved = publication.reload.attributes
    expect(publication.lock_version).to eq(1)
    allow(Publication).to receive(:transaction).and_call_original
    submit(edit_token: hidden("edit_token"))
    expect(response).to redirect_to(path)
    expect(publication.reload.attributes).to eq(saved)
    expect(publication.edit_attempts.count).to eq(1)
  end

  context "with forgery protection" do
    around do |example|
      original = ApplicationController.allow_forgery_protection
      ApplicationController.allow_forgery_protection = true
      example.run
    ensure
      ApplicationController.allow_forgery_protection = original
    end

    it "rejects a foreign origin without reflecting the submitted draft" do
      patch path, params: { publication: draft, edit_token: token }, headers: { "Origin" => "https://other.example" }
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).not_to include(draft[:title])
      expect(publication.reload.lock_version).to eq(0)
    end

    it "requires a fresh CSRF token after a same-origin form expires" do
      payload = { publication: draft, edit_token: token }
      origin = { "Origin" => "http://www.example.com" }
      patch path, params: payload, headers: origin
      expect(response).to have_http_status(:unprocessable_content)
      expect(page.at_css("[role=alert]").text).to include("Your session changed")
      expect_draft
      expect(publication.reload.lock_version).to eq(0)
      patch path, params: payload.merge(authenticity_token: hidden("authenticity_token")), headers: origin
      expect(response).to redirect_to(path)
      expect(publication.reload.lock_version).to eq(1)
    end

    it "keeps only the same-origin browser's draft through session expiry and rechecks the account" do
      payload = { publication: draft, edit_token: token, authenticity_token: hidden("authenticity_token") }
      origin = { "Origin" => "http://www.example.com" }
      travel Session::LIFETIME + 1.second do
        patch path, params: payload, headers: origin
        expect(response).to have_http_status(:unauthorized)
        expect_draft
        expect(page.at_css("[role=alert] a[target=_blank]")["href"]).to eq(access_path)
        expect(response.body).not_to include(publication.title, publication.description, channel.name)
        expect(publication.reload.lock_version).to eq(0)

        cookies[:overwatch_access] = session_cookie_for(owner)
        patch path, params: payload, headers: origin
        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include(draft[:title], publication.title)
        cookies[:overwatch_access] = session_cookie_for(author)
        patch path, params: payload, headers: origin
        expect(response).to redirect_to(path)
        expect(publication.reload.lock_version).to eq(1)
      end
    end
  end

  context "with competing updates" do
    self.use_transactional_tests = false

    after do
      Publication.where(channel:).delete_all
      PublicationAttempt.where(author:).delete_all
      ChannelMembership.where(channel:).delete_all
      channel.destroy!
      author.destroy!
      owner.destroy!
    end

    it "serializes a repeated submission and a competing tab under the publication lock" do
      first = open_editor
      second = open_editor
      endpoint = path
      cookie = session_cookie_for(author)
      clients = Array.new(3) { open_session.tap { |client| client.cookies[:overwatch_access] = cookie } }
      edits = [[first, draft], [first, draft], [second, draft.merge(title: "Another tab")]]
      pids = Queue.new
      workers = []
      publication.with_lock do
        workers = edits.each_with_index.map do |(edit_token, fields), index|
          Thread.new do
            Publication.with_connection do |connection|
              pids << Integer(connection.select_value("SELECT pg_backend_pid()"))
              client = clients[index]
              client.patch(endpoint, params: { edit_token:, publication: fields })
              client.response.status
            end
          end
        end
        Timeout.timeout(10) do
          ids = Array.new(workers.size) { pids.pop }.join(", ")
          Publication.with_connection do |connection|
            loop do
              connection.execute("SELECT pg_stat_clear_snapshot()")
              waiting = connection.select_value(<<~SQL)
                SELECT count(*) FROM pg_stat_activity WHERE pid IN (#{ids})
                  AND wait_event_type = 'Lock' AND query LIKE '%FOR UPDATE%'
              SQL
              break if waiting == workers.size
              sleep 0.01
            end
          end
        end
      end
      results = workers.map(&:value)
      expect(publication.reload.lock_version).to eq(1)
      expect(publication.edit_attempts.count).to eq(1)
      expect(results).to eq(publication.title == draft[:title] ? [303, 303, 409] : [409, 409, 303])
    ensure
      workers&.each(&:join)
    end
  end
end
