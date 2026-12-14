class HomeController < ApplicationController
  include LoadsPublicationFeed

  before_action :no_store
  before_action :read_listing_cursor
  after_action :verify_policy_scoped

  def show
    load_publication_feed
  end
end
