require "rails_helper"
require_relative "../support/channel_users"

RSpec.describe "Deleting a publication", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include ChannelUsers

  let(:author) { create_channel_user("delete_writer") }
  let(:owner) { create_channel_user("delete_owner") }
  let(:channel) { Channel.create!(owner:, name: "River Watch", description: "Water updates", slug: "river-watch") }
  let(:original) do
    { channel_id: channel.id, attempt_id: SecureRandom.uuid, title: "River <report>", description: "Water at the bridge." }
  end
  let(:publication) do
    channel.channel_memberships.create!(user: author)
    Publication.create!(author:, **original)
  end
  let(:path) { publication_path(publication) }
  let(:cookie) { session_cookie_for(author) }
  let(:token) { open_detail }

  before do
    cookies[:overwatch_access] = cookie
    allow(Rails.configuration.x.lumetral).to receive(:public_origin).and_return("https://lumetral.example")
  end

  def page
    Nokogiri::HTML5(response.body)
  end

  def open_detail
    get path
    expect(response).to have_http_status(:ok)
    page.at_css("dialog input[name=deletion_token]")["value"]
  end

  def expect_missing
    expect(response).to have_http_status(:not_found)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    expect(page.at_css("main h1").text).to eq("Publication unavailable")
    expect(page.css("main form, dialog, link[rel=canonical], meta[property^='og:'], meta[name^='twitter:']")).to be_empty
    expect(response.body).not_to include("River &lt;report&gt;", original[:description], publication.description, publication.attempt_id)
    expect(page.at_css("head title").text).not_to include(publication.title)
  end

  it "offers a single explicit confirmation and a non-submitting Cancel without changing the publication" do
    saved = publication.reload.attributes
    open_detail
    button = page.at_css("#publication-actions hr + button[type=button][aria-haspopup=dialog]")
    expect(button.text.squish).to eq("Delete")
    expect(button["data-action"].split).to eq(%w[publication-actions#close publication-deletion#open])
    dialog = page.at_css("main dialog:not([open])")
    expect(dialog.at_css("##{dialog['aria-labelledby']}").text).to eq("Delete publication?")
    expect(dialog.at_css("#delete-title").text).to eq(publication.title)
    expect(dialog.at_css("#delete-warning").text).to eq("This publication will be permanently deleted. This action cannot be undone.")
    form = dialog.at_css("form[method=post]")
    expect(form["action"]).to eq(path)
    expect(form.at_css("input[name=_method]")["value"]).to eq("delete")
    expect(form.at_css("button[type=button][autofocus]").text.squish).to eq("Cancel")
    expect(form.css("input:not([type=hidden])").map { |input| input["value"] }).to eq(["Delete publication"])
    expect(publication.reload.attributes).to eq(saved)
  end

  it "rejects missing, changed, wrong-purpose and misplaced confirmations, including a token for a different post" do
    other = Publication.create!(author:, channel:, title: "Separate", description: "Another post", attempt_id: SecureRandom.uuid)
    valid = token
    get edit_publication_path(publication)
    edit_token = page.at_css("input[name=edit_token]")["value"]
    [nil, "bad", valid + "x", [valid], "a" * 1025, edit_token].each do |invalid|
      delete path, params: { deletion_token: invalid }
      expect_missing
    end
    get path, params: { deletion_token: valid, _method: "delete" }
    expect(response).to have_http_status(:ok)
    delete "#{path}?deletion_token=#{CGI.escape(valid)}"
    expect_missing
    delete publication_path(other), params: { deletion_token: valid, id: publication.id }
    expect_missing
    expect(Publication.count).to eq(2)
  end

  it "rejects guests, other accounts, the channel owner, a replaced session and expiry" do
    valid = token
    member = create_channel_user("delete_reader")
    channel.channel_memberships.create!(user: member)
    [owner, member, create_channel_user("delete_outsider"), nil, author].each do |reader|
      cookies[:overwatch_access] = reader && session_cookie_for(reader)
      get path
      expect(page.css("main dialog, #publication-actions [aria-haspopup=dialog]")).to be_empty unless reader == author
      delete path, params: { deletion_token: valid }
      expect_missing
    end
    cookies[:overwatch_access] = cookie
    travel Session::LIFETIME + 1.second do
      delete path, params: { deletion_token: valid }
      expect_missing
    end
    expect(publication.reload.attributes).to include("title" => original[:title], "lock_version" => 0)
  end

  it "checks both current visibility and the destroy policy even with a signed confirmation" do
    valid = token
    travel_to(1.day.ago) do
      delete path, params: { deletion_token: valid }
      expect_missing
    end
    allow_any_instance_of(PublicationPolicy).to receive(:destroy?).and_return(false)
    delete path, params: { deletion_token: valid }
    expect_missing
    expect(Publication.exists?(publication.id)).to be(true)
  end

  it "removes the row and edit receipts, preserves other records and announces success once on the original channel" do
    get edit_publication_path(publication)
    edit_token = page.at_css("input[name=edit_token]")["value"]
    patch path, params: { edit_token:, publication: { title: "New reading", description: "Revised water level." } }
    expect(publication.reload.edit_attempts.count).to eq(1)
    other = Publication.create!(author:, channel:, title: "Separate", description: "Another post", attempt_id: SecureRandom.uuid)
    saved = [other.reload.attributes, channel.reload.attributes, channel.channel_memberships.order(:id).pluck(:user_id)]
    [root_path, channel_path(channel.slug)].each do |feed|
      get feed
      expect(page.at_css("article a[href='#{path}']")).to be_present
    end
    get path
    expect(page.at_css("link[rel=canonical]")["href"]).to eq("https://lumetral.example#{path}")
    expect(page.at_css("meta[property='og:description']")["content"]).to eq(publication.description)

    delete path, params: { deletion_token: token, channel_id: 0, return_to: "https://other.example" }
    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(channel_path(channel.slug))
    expect(Publication.exists?(publication.id)).to be(false)
    expect(PublicationEditAttempt.where(publication_id: publication.id)).to be_empty
    expect(PublicationAttempt.find_by!(author:, attempt_id: original[:attempt_id]).attributes.keys).to match_array(%w[author_id attempt_id])
    expect([other.reload.attributes, channel.reload.attributes, channel.channel_memberships.order(:id).pluck(:user_id)]).to eq(saved)
    follow_redirect!
    notice = page.at_css("main [role=status][autofocus]")
    expect(notice.text.squish).to eq("Publication deleted")
    expect(notice.previous_element["href"]).to eq(channels_path)
    expect(notice.next_element.at_css("h1").text).to eq(channel.name)
    [channel_path(channel.slug), root_path].each do |feed|
      get feed
      expect(page.at_css("article a[href='#{publication_path(other)}']")).to be_present
      expect(response.body).not_to include(path, publication.title, publication.description, "Publication deleted")
    end
    get path
    expect_missing
  end

  it "allows the author to confirm after leaving the channel" do
    publication
    channel.channel_memberships.find_by!(user: author).destroy!
    delete path, params: { deletion_token: token }
    expect(response).to redirect_to(channel_path(channel.slug))
    expect(Publication.exists?(publication.id)).to be(false)
  end

  it "returns a generic public 404 and rejects repeat deletion, stale editing and creation replay" do
    get edit_publication_path(publication)
    edit_token = page.at_css("input[name=edit_token]")["value"]
    delete path, params: { deletion_token: token }
    expect(response).to have_http_status(:see_other)
    follow_redirect!
    delete path, params: { deletion_token: token }
    expect_missing
    patch path, params: { edit_token:, publication: { title: "Late edit", description: "Pending text" } }
    expect_missing
    post create_publication_path, params: { publication: original }
    expect(response).to have_http_status(:gone)
    expect(response.body).not_to include(original[:description], "Publication deleted")
    expect(Publication.count).to eq(0)
    [author, owner, nil].each do |reader|
      cookies[:overwatch_access] = reader && session_cookie_for(reader)
      get publication_path(SecureRandom.uuid)
      missing = page.at_css("main").to_html
      get path
      expect_missing
      expect(page.at_css("main").to_html).to eq(missing)
    end
  end

  it "removes the entry from both lists including pages reached with pre-deletion cursors" do
    publication
    travel 1.hour do
      25.times do |i|
        Publication.create!(author:, channel:, title: "Newer #{i}", description: "Current", attempt_id: SecureRandom.uuid)
      end
      feeds = [root_path, channel_path(channel.slug)]
      later = feeds.map do |feed|
        get feed
        cursor = page.at_css("a[rel=next]")["href"]
        get cursor
        expect(page.at_css("article a[href='#{path}']")).to be_present
        cursor
      end
      delete path, params: { deletion_token: token }
      expect(response).to redirect_to(channel_path(channel.slug))
      (feeds + later).each do |url|
        get url
        expect(response).to have_http_status(:ok)
        expect(page.at_css("article a[href='#{path}']")).to be_nil
        expect(page.css("main article").size).to eq(feeds.include?(url) ? 25 : 0)
        expect(response.body).not_to include(publication.description)
      end
    end
  end

  it "requires a new confirmation even if a stale request supplies the current version" do
    old = token
    publication.update!(description: "Changed since the dialog opened.")
    delete path, params: { deletion_token: old, lock_version: publication.lock_version }
    expect(response).to have_http_status(:conflict)
    expect(page.at_css("main [role=alert]").text).to include("Review the latest version and confirm again")
    expect(page.at_css("main a")["href"]).to eq(path)
    expect(page.css("main form, link[rel=canonical]")).to be_empty
    expect(response.body).not_to include("Publication deleted", publication.description)
    fresh = open_detail
    expect(fresh).not_to eq(old)
    expect(page.at_css("main article").text).to include(publication.description)
    delete path, params: { deletion_token: fresh }
    expect(response).to redirect_to(channel_path(channel.slug))
  end

  it "rolls back both the publication and its edit receipts on failure, then permits a safe retry" do
    get edit_publication_path(publication)
    edit_token = page.at_css("input[name=edit_token]")["value"]
    patch path, params: { edit_token:, publication: { title: "Revised report", description: "Higher water." } }
    saved = publication.reload.attributes
    receipts = publication.edit_attempts.map(&:attributes)
    expect(receipts.size).to eq(1)
    allow(PublicationAttempt).to receive(:insert).and_raise(ActiveRecord::LockWaitTimeout)
    delete path, params: { deletion_token: token }
    expect(response).to have_http_status(:service_unavailable)
    expect(page.at_css("main [role=alert]").text).to include("couldn’t confirm the deletion")
    expect(page.at_css("main a")["href"]).to eq(path)
    expect(response.body).not_to include("Publication deleted", publication.description)
    expect(publication.reload.attributes).to eq(saved)
    expect(publication.edit_attempts.map(&:attributes)).to eq(receipts)
    allow(PublicationAttempt).to receive(:insert).and_call_original
    delete path, params: { deletion_token: open_detail }
    expect(response).to redirect_to(channel_path(channel.slug))
    expect(Publication.exists?(publication.id)).to be(false)
  end

  it "does not claim success after losing the commit response or replay the delete" do
    valid = token
    allow(Publication).to receive(:transaction).and_wrap_original do |transaction, &operation|
      transaction.call(&operation)
      raise ActiveRecord::ConnectionFailed
    end
    delete path, params: { deletion_token: valid }
    expect(response).to have_http_status(:service_unavailable)
    expect(response.body).not_to include("Publication deleted")
    expect(Publication.exists?(publication.id)).to be(false)
    allow(Publication).to receive(:transaction).and_call_original
    delete path, params: { deletion_token: valid }
    expect_missing
  end

  it "provides a safe read link if the session lookup fails before deletion" do
    valid = token
    allow(Session).to receive(:resume).and_raise(ActiveRecord::ConnectionFailed)
    delete path, params: { deletion_token: valid }
    expect(response).to have_http_status(:service_unavailable)
    expect(page.at_css("main a")["href"]).to eq(path)
    expect(page.css("main form, link[rel=canonical]")).to be_empty
    expect(response.body).not_to include("Publication deleted", publication.description)
    expect(Publication.exists?(publication.id)).to be(true)
  end

  context "with forgery protection" do
    around do |example|
      original = ApplicationController.allow_forgery_protection
      ApplicationController.allow_forgery_protection = true
      example.run
    ensure
      ApplicationController.allow_forgery_protection = original
    end

    it "requires CSRF protection in addition to the deletion confirmation" do
      payload = { deletion_token: token }
      csrf = page.at_css("dialog input[name=authenticity_token]")["value"]
      delete path, params: payload
      expect(response).to have_http_status(:unprocessable_content)
      delete path, params: payload, headers: { "Origin" => "http://www.example.com" }
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.headers["Cache-Control"]).to eq("no-store")
      expect(page.at_css("main [role=alert]").text).to include("This confirmation expired")
      expect(page.at_css("main a")["href"]).to eq(path)
      expect(page.css("main form, link[rel=canonical]")).to be_empty
      payload[:authenticity_token] = csrf
      delete path, params: payload, headers: { "Origin" => "https://other.example" }
      expect(response).to have_http_status(:unprocessable_content)
      expect(Publication.exists?(publication.id)).to be(true)
      delete path, params: payload, headers: { "Origin" => "http://www.example.com" }
      expect(response).to redirect_to(channel_path(channel.slug))
    end
  end

  context "with concurrent requests" do
    self.use_transactional_tests = false

    after do
      @workers&.each(&:join)
    ensure
      Publication.where(channel:).delete_all
      PublicationAttempt.where(author:).delete_all
      ChannelMembership.where(channel:).delete_all
      channel.destroy!
      author.destroy!
      owner.destroy!
    end

    # Wait for PostgreSQL to confirm contention before releasing the first writer.
    def blocked_request(method, url, headers: {}, **params)
      client = open_session
      client.cookies[:overwatch_access] = cookie
      pid = Queue.new
      worker = Thread.new do
        Publication.with_connection do |connection|
          pid << Integer(connection.select_value("SELECT pg_backend_pid()"))
          client.public_send(method, url, params:, headers:)
          client.response
        end
      end
      (@workers ||= []) << worker
      Timeout.timeout(10) do
        process = pid.pop
        Publication.with_connection do |connection|
          # Poll the live lock graph, bypassing the request's query cache.
          until connection.execute("SELECT 1 WHERE cardinality(pg_blocking_pids(#{process})) > 0").any?
            raise "Request completed without contention (#{worker.value.status})" unless worker.alive?
            sleep 0.01
          end
        end
      end
      worker
    end

    it "preserves an edit committed while the deletion waits" do
      worker = nil
      publication.with_lock do
        worker = blocked_request(:delete, path, deletion_token: token)
        publication.update!(title: "Newer version")
      end
      expect(worker.value.status).to eq(409)
      expect(publication.reload.title).to eq("Newer version")
    end

    it "rejects both edits and deletion if the session is revoked while waiting for the publication" do
      get edit_publication_path(publication)
      edit_token = page.at_css("input[name=edit_token]")["value"]
      saved = publication.reload.attributes
      publication.with_lock do
        blocked_request(:delete, path, deletion_token: token)
        blocked_request(:patch, path, edit_token:, publication: { title: "Late update", description: "Late text" })
        author.sessions.sole.destroy!
      end
      expect(@workers.map { |worker| worker.value.status }).to eq([404, 404])
      expect(publication.reload.attributes).to eq(saved)
      expect(publication.edit_attempts).to be_empty
    end

    it "keeps only the same-origin draft if the session expires during the lock wait" do
      get edit_publication_path(publication)
      edit_token = page.at_css("input[name=edit_token]")["value"]
      draft = { title: "Pending report", description: "Pending text" }
      worker = nil
      publication.with_lock do
        worker = blocked_request(:patch, path, headers: { "Origin" => "http://www.example.com" }, edit_token:, publication: draft)
        author.sessions.sole.update!(expires_at: 1.second.ago)
      end
      result = worker.value
      expect(result.status).to eq(401)
      expect(result.body).to include(draft[:title], draft[:description], "Sign in in another tab")
      expect(result.body).not_to include(publication.description, channel.name)
      header = Nokogiri::HTML5(result.body).at_css("header")
      expect(header.at_css("a[href='#{access_path}']")).to be_present
      expect(header.at_css("a[href='#{new_publication_path}']")).to be_nil
      expect(publication.reload.lock_version).to eq(0)
      expect(publication.edit_attempts).to be_empty
    end

    it "serializes a duplicate, a pending edit and a creation replay behind a real deletion" do
      get edit_publication_path(publication)
      edit_token = page.at_css("input[name=edit_token]")["value"]
      valid = token
      expect(PublicationAttempt).to receive(:insert).once.and_wrap_original do |insert, *args|
        # The delete ran but its transaction has not committed yet.
        blocked_request(:delete, path, deletion_token: valid)
        blocked_request(:patch, path, edit_token:, publication: { title: "Late update", description: "Late text" })
        blocked_request(:post, create_publication_path, publication: original)
        insert.call(*args)
      end
      delete path, params: { deletion_token: valid }
      expect(response).to redirect_to(channel_path(channel.slug))
      expect(@workers.map { |worker| worker.value.status }).to eq([404, 404, 410])
      expect(Publication.where(author:).count).to eq(0)
      expect(PublicationAttempt.where(author:).count).to eq(1)
    end
  end
end
