class ChannelsController < ApplicationController
  before_action :prevent_indexing, except: %i[index show]
  include LoadsPublicationFeed

  before_action :no_store
  before_action :read_listing_cursor, only: %i[index show]
  after_action :verify_policy_scoped, only: :index
  after_action :verify_authorized, except: :index

  rescue_from Pundit::NotAuthorizedError do
    destination = action_name == "join" ? access_path(channel: @channel.slug) : access_path
    redirect_to destination, status: :see_other
  end

  def index
    directory = policy_scope(Channel).select(:id, :created_at, :name, :description, :slug).directory_order
    @channels = paginate_public_listing(directory, purpose: "channel_directory", timestamp: :created_at)
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::StatementInvalid => error
    skip_policy_scope
    report_public_read_failure(error)
    render :unavailable, locals: { title: t("channels.directory_unavailable"), retry_path: channels_path(after: @listing_cursor) }
  end

  def show
    load_channel
    authorize @channel
    @member = current_user && @channel.channel_memberships.exists?(user: current_user)
    load_publication_feed(channel: @channel)
  rescue ActiveRecord::RecordNotFound
    skip_authorization
    render :unavailable, status: :not_found, locals: { retry_path: nil }
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::StatementInvalid => error
    skip_authorization
    report_public_read_failure(error)
    render :unavailable, locals: { retry_path: channel_path(request.path_parameters.fetch(:slug), after: @listing_cursor) }
  end

  def join
    load_channel
    authorize @channel
    @channel.channel_memberships.create_or_find_by!(user: current_user)
    redirect_to channel_path(@channel.slug), status: :see_other
  rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout
    raise unless @channel

    @join_error = true
    load_publication_feed(channel: @channel)
    render :show, status: :service_unavailable
  end

  def new
    @channel = Channel.new(owner: current_user)
    authorize @channel
  end

  def create
    @submitted_channel_fields = params.expect(channel: [:name, :slug, :description])
    @channel = Channel.new(owner: current_user)
    authorize @channel
    @channel.assign_attributes(@submitted_channel_fields)
    save_channel
  rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout
    @channel&.errors&.add(:base, :creation_failed)
    @current_session = nil unless @channel
    skip_authorization unless @channel
    render :new, status: :service_unavailable
  rescue ActiveRecord::ConnectionNotEstablished, ActiveRecord::ConnectionFailed
    @current_session = nil
    @channel = nil
    skip_authorization
    render :new, status: :service_unavailable
  end

  private

  def save_channel
    if @channel.save
      redirect_to channel_path(@channel.slug), status: :see_other, flash: { channel_created: @channel.slug }
    elsif @channel.errors.of_kind?(:base, :creation_failed)
      render :new, status: :service_unavailable
    else
      render :new, status: monthly_limit? ? :too_many_requests : :unprocessable_content
    end
  rescue ActiveRecord::RecordNotUnique
    raise unless Channel.exists?(slug: @channel.slug)

    @channel.errors.add(:slug, :taken)
    render :new, status: :conflict
  end

  def load_channel
    @channel = policy_scope(Channel).includes(:owner).find_by!(slug: request.path_parameters.fetch(:slug))
  end

  def monthly_limit?
    @channel&.errors&.of_kind?(:base, :monthly_limit)
  end
  helper_method :monthly_limit?
end
