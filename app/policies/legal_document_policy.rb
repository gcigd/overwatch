class LegalDocumentPolicy
  def initialize(_user, _record)
  end

  def show?
    Rails.env.local?
  end
end
