class ChannelsController < ApplicationController
  include LoadsPublicationFeed

  before_action :no_store
  before_action :load_channel, only: %i[show join]
  after_action :verify_policy_scoped, only: :index
  after_action :verify_authorized, except: :index

  rescue_from Pundit::NotAuthorizedError do
    destination = action_name == "join" ? access_path(channel: @channel.slug) : access_path
    redirect_to destination, status: :see_other
  end

  def index
    @channels = policy_scope(Channel).select(:name, :description, :slug).order(created_at: :desc, id: :asc).load
  end

  def show
    authorize @channel
    @member = current_user && @channel.channel_memberships.exists?(user: current_user)
    load_publication_feed(Publication.where(channel: @channel))
  end

  def join
    authorize @channel
    @channel.channel_memberships.create_or_find_by!(user: current_user)
    redirect_to channel_path(@channel.slug), status: :see_other
  rescue ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout
    @join_error = true
    load_publication_feed(Publication.where(channel: @channel))
    render :show, status: :service_unavailable
  end

  def new
    @channel = Channel.new(owner: current_user)
    authorize @channel
  end

  def create
    @channel = Channel.new(owner: current_user)
    authorize @channel
    @channel.assign_attributes(params.expect(channel: [:name, :slug, :description]))

    if @channel.save
      redirect_to member_path, status: :see_other, flash: { channel_created: @channel.slug }
    else
      render :new, status: monthly_limit? ? :too_many_requests : :unprocessable_content
    end
  rescue ActiveRecord::RecordNotUnique
    raise unless Channel.exists?(slug: @channel.slug)

    @channel.errors.add(:slug, :taken)
    render :new, status: :conflict
  end

  private

  def load_channel
    @channel = policy_scope(Channel).find_by!(slug: request.path_parameters.fetch(:slug))
  end

  def monthly_limit?
    @channel.errors.of_kind?(:base, :monthly_limit)
  end
  helper_method :monthly_limit?
end
