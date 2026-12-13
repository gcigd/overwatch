require "rails_helper"

RSpec.describe "Home", type: :request do
  it "returns the greeting and links to both local legal documents" do
    get root_path

    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("h1").text).to eq("Hello, world!")
    expect(page.css("footer nav a").map { |link| [ link.text, link["href"] ] }).to eq(
      [ [ "Terms of Use", legal_document_path("terms") ],
        [ "Privacy Notice", legal_document_path("privacy") ] ]
    )
  end

  it "keeps the plain greeting outside the local environments" do
    allow(Rails.env).to receive(:local?).and_return(false)

    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to eq("Hello, world!")
  end
end
