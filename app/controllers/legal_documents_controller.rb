class LegalDocumentsController < ApplicationController
  after_action :verify_authorized
  rescue_from Pundit::NotAuthorizedError, with: :hide_draft

  def show
    authorize LegalDocument, :show?
    @documents = LegalDocument.current_documents
    @document = @documents[request.path_parameters.fetch(:document)]

    render :not_found, status: :not_found unless @document
  end

  private

  def hide_draft
    head :not_found
  end
end
