class ChannelsController < ApplicationController
  before_action :no_store
  after_action :verify_authorized

  rescue_from Pundit::NotAuthorizedError do
    redirect_to access_path, status: :see_other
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

  def monthly_limit?
    @channel.errors.of_kind?(:base, :monthly_limit)
  end
  helper_method :monthly_limit?
end
