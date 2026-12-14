class LegalDocumentsController < ApplicationController
  def terms
  end

  def privacy
  end

  def not_found
    render :not_found, status: :not_found
  end
end
