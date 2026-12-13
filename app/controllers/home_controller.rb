class HomeController < ApplicationController
  def show
    return render plain: "Hello, world!" unless policy(LegalDocument).show?

    @documents = LegalDocument.current_documents
  end
end
