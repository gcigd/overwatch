class MembersController < ApplicationController
  before_action :prevent_indexing
  before_action :no_store
  after_action :verify_authorized

  rescue_from Pundit::NotAuthorizedError do
    redirect_to access_path
  end

  def show
    authorize :member
  end
end
