class PublicationsController < ApplicationController
  before_action :prevent_indexing
  before_action :no_store
  before_action :load_publication, only: %i[show edit]
  before_action :read_edit, only: :update
  after_action :verify_policy_scoped, only: %i[show edit update]
  after_action :verify_authorized, except: :show

  rescue_from Pundit::NotAuthorizedError, with: :reject_composer
  rescue_from ActionController::InvalidAuthenticityToken, with: :recover_composer

  def new
    authorize Publication
    @publication = current_user.publications.build(attempt_id: SecureRandom.uuid)
    @channels = member_channels
    slug = params.permit(:channel)[:channel]
    origin = @channels.find { |channel| channel.slug == slug }
    @origin_channel = origin&.slug
    @publication.channel = origin || (@channels.first if @channels.one?)
  end

  def create
    @publication = submitted_publication
    authorize Publication, :new?

    # The account lock serializes a logical attempt even when the channel changes.
    outcome = current_user.with_lock do
      original = current_user.publications.lock.find_by(attempt_id: @publication.attempt_id)
      if original
        replay(original)
      elsif PublicationAttempt.exists?(author: current_user, attempt_id: @publication.attempt_id)
        :gone
      elsif @publication.valid?
        publish
      else
        :unprocessable_content
      end
    end

    if outcome.is_a?(Publication)
      redirect_to publication_path(outcome), status: :see_other
    elsif outcome == :gone
      render :unavailable, status: :gone, locals: { retry_path: nil }
    else
      render_composer(status: outcome)
    end
  rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout
    return render_unavailable_composer unless @publication

    @publication.errors.add(:base, :temporarily_unavailable)
    render_composer(status: :service_unavailable)
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    render_unavailable_composer
  end

  def show
  end

  def edit
    authorize @publication
    @edit_token = edit_verifier.generate([@publication.lock_version, SecureRandom.uuid], purpose: @publication.id)
  rescue Pundit::NotAuthorizedError
    render_missing_publication
  end

  def update
    outcome = Publication.transaction do
      @publication = policy_scope(Publication).lock.includes(:channel).find(@publication_id)
      authorize @publication
      save_edit
    end

    if outcome == :ok
      redirect_to publication_path(@publication), status: :see_other
    else
      render :edit, status: outcome
    end
  rescue ActiveRecord::RecordNotFound, Pundit::NotAuthorizedError
    skip_authorization unless @publication
    render_missing_publication
  rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout,
      ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    render_edit_retry
  end

  private

  def edit_verifier
    Rails.application.message_verifier(:publication_edit)
  end

  def read_edit
    @publication_id = request.path_parameters.fetch(:id)
    @edit_token = params[:edit_token]
    if @edit_token.is_a?(String) && @edit_token.bytesize <= 1024
      @edit_version, @edit_attempt_id = edit_verifier.verified(@edit_token, purpose: @publication_id)
    end
    return render_missing_publication unless @edit_attempt_id

    fields = params.expect(publication: [:title, :description])
    @submitted_publication_fields = { title: fields[:title], description: fields[:description] }
    return head :bad_request unless @submitted_publication_fields.values.all? { |value| value.nil? || value.is_a?(String) }

    # An expired browser session may recover its own input, never the stored record.
    if request.origin == request.base_url && !current_user
      @session_required = true
      render :edit, status: :unauthorized
    end
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    render_edit_retry
  end

  def save_edit
    @publication.assign_attributes(@submitted_publication_fields)

    # A lost response can be retried even after a different edit has committed.
    attempt = @publication.edit_attempts.find_by(attempt_id: @edit_attempt_id)
    return :ok if attempt && attempt.content_digest == @publication.composition_digest
    if attempt || @publication.lock_version != @edit_version
      @publication.errors.add(:base, :edit_conflict)
      return :conflict
    end
    return :unprocessable_content unless @publication.valid?
    return :unprocessable_content if confirmation_required?

    @publication.save! if @publication.changed?
    @publication.edit_attempts.create!(attempt_id: @edit_attempt_id, content_digest: @publication.composition_digest)
    :ok
  end

  def render_edit_retry
    @current_session = nil
    @publication = nil
    skip_policy_scope
    skip_authorization
    render :edit, status: :service_unavailable
  end

  def load_publication
    id = request.path_parameters.fetch(:id)
    @publication = policy_scope(Publication).includes(:author, :channel).find_by(id:)
    render_missing_publication unless @publication
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::StatementInvalid => error
    report_public_read_failure(error)
    retry_path = action_name == "edit" ? edit_publication_path(id) : publication_path(id)
    render :unavailable, locals: { retry_path: }
  end

  def render_missing_publication
    render :unavailable, status: :not_found, locals: { retry_path: nil }
  end

  def submitted_publication
    slug = params[:origin_channel]
    @origin_channel = slug if Channel.valid_slug?(slug)
    @submitted_publication_fields = params.expect(publication: [:title, :description, :channel_id, :attempt_id])
    Publication.new(@submitted_publication_fields.merge(author: current_user))
  end

  def recover_composer(error)
    raise error unless request.origin == request.base_url && %w[create update].include?(action_name)

    no_store
    return recover_edit if action_name == "update"

    @publication = submitted_publication
    if current_user
      @publication.errors.add(:base, :session_changed)
      render_composer(status: :unprocessable_content)
    else
      @session_required = true
      render_composer(status: :unauthorized)
    end
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    render_unavailable_composer
  end

  def recover_edit
    read_edit
    return if performed?

    @publication = policy_scope(Publication).includes(:channel).find(@publication_id)
    authorize @publication
    @publication.assign_attributes(@submitted_publication_fields)
    @publication.errors.add(:base, :session_changed)
    render :edit, status: :unprocessable_content
  rescue ActiveRecord::RecordNotFound, Pundit::NotAuthorizedError
    render_missing_publication
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    render_edit_retry
  end

  def render_unavailable_composer
    @current_session = nil
    @publication = nil
    skip_authorization
    render :new, status: :service_unavailable
  end

  def publish
    authorize @publication
    return :unprocessable_content if confirmation_required?

    # Keep the verified membership through the insert.
    membership = current_user.channel_memberships.lock.find_by(channel_id: @publication.channel_id)
    raise Pundit::NotAuthorizedError unless membership

    @publication.save!
    @publication
  end

  def confirmation_required?
    return false unless PublicationContactWarning.detected?(@publication)
    if params[:confirmed] == "yes" && PublicationContactWarning.confirmed?(@publication, params[:confirmation_token].to_s)
      return false
    end

    @confirmation_token = PublicationContactWarning.issue(@publication)
    true
  end

  def replay(original)
    return original if original.content_digest == @publication.composition_digest

    @attempt_conflict = true
    @publication.errors.add(:base, :attempt_conflict)
    :conflict
  end

  def reject_composer
    if action_name == "new"
      redirect_to access_path, status: :see_other
    elsif current_user
      @publication.errors.add(:base, :membership_required)
      render_composer(status: :forbidden)
    else
      @session_required = true
      render_composer(status: :unauthorized)
    end
  end

  def member_channels
    current_user.channels.select(:id, :name, :slug).order(:name, :id).to_a
  end

  def render_composer(status:)
    @channels = current_user ? member_channels : []
    render :new, status:
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    raise unless @submitted_publication_fields

    render_unavailable_composer
  end
end
