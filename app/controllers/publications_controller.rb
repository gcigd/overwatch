class PublicationsController < ApplicationController
  before_action :no_store
  after_action :verify_policy_scoped, only: :show
  after_action :verify_authorized, except: :show

  rescue_from Pundit::NotAuthorizedError, with: :reject_composer
  rescue_from ActionController::InvalidAuthenticityToken, with: :recover_composer

  def new
    authorize Publication
    @publication = current_user.publications.build(attempt_id: SecureRandom.uuid)
    @publication.channel = member_channels.find_by(slug: params.permit(:channel)[:channel])
    @origin_channel = @publication.channel&.slug
    render_composer
  end

  def create
    @publication = submitted_publication
    authorize Publication, :new?

    # The account lock serializes a logical attempt even when the channel changes.
    current_user.with_lock do
      original = current_user.publications.find_by(attempt_id: @publication.attempt_id)
      if original
        replay(original)
      elsif @publication.valid?
        publish
      else
        render_composer(status: :unprocessable_content)
      end
    end
  rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout
    return render_unavailable_composer unless @publication

    @publication.errors.add(:base, :temporarily_unavailable)
    render_composer(status: :service_unavailable)
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    render_unavailable_composer
  end

  def show
    @publication = policy_scope(Publication).includes(:author, :channel).find_by(id: params[:id])
    render :unavailable, status: :not_found, locals: { retry_path: nil } unless @publication
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::StatementInvalid => error
    skip_policy_scope
    report_public_read_failure(error)
    render :unavailable, locals: { retry_path: publication_path(request.path_parameters.fetch(:id)) }
  end

  private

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
      render_composer(status: :unprocessable_content)
    else
      # Keep the verified membership through the insert.
      membership = current_user.channel_memberships.lock.find_by(channel_id: @publication.channel_id)
      raise Pundit::NotAuthorizedError unless membership

      @publication.save!
      redirect_to publication_path(@publication), status: :see_other
    end
  end

  def replay(original)
    if original.content_digest == @publication.composition_digest
      redirect_to publication_path(original), status: :see_other
    else
      @attempt_conflict = true
      @publication.errors.add(:base, :attempt_conflict)
      render_composer(status: :conflict)
    end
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
    current_user.channels.order(:name, :id)
  end

  def render_composer(status: :ok)
    @channels = current_user ? member_channels.to_a : []
    @publication.channel = @channels.first if @publication.channel_id.nil? && @channels.one? && status == :ok
    render :new, status:
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    raise unless @submitted_publication_fields

    render_unavailable_composer
  end
end
