class PublicationsController < ApplicationController
  before_action :prevent_indexing
  before_action :no_store
  before_action :load_publication, only: %i[show edit]
  after_action :verify_policy_scoped, only: %i[show edit]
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
  rescue Pundit::NotAuthorizedError
    render_missing_publication
  end

  private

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
    raise error unless action_name == "create" && request.origin == request.base_url

    no_store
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

  def render_unavailable_composer
    @current_session = nil
    @publication = nil
    skip_authorization
    render :new, status: :service_unavailable
  end

  def publish
    authorize @publication
    if PublicationContactWarning.detected?(@publication) &&
        (params[:confirmed] != "yes" || !PublicationContactWarning.confirmed?(@publication, params[:confirmation_token].to_s))
      @confirmation_token = PublicationContactWarning.issue(@publication)
      :unprocessable_content
    else
      # Keep the verified membership through the insert.
      membership = current_user.channel_memberships.lock.find_by(channel_id: @publication.channel_id)
      raise Pundit::NotAuthorizedError unless membership

      @publication.save!
      @publication
    end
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
