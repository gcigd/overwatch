class LegalDocumentPolicy
  def initialize(_user, _record)
  end

  def show?
    Rails.env.local? || Rails.configuration.x.lumetral.published_documents.any?
  end
end
