class HomeController < ApplicationController
  def show
    return render plain: "Hello, world!" unless policy(LegalDocument).show?
  end
end
