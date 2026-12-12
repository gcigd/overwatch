require "rails_helper"

RSpec.describe "Home", type: :request do
  it "returns the greeting from the root URL" do
    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to eq("Hello, world!")
  end
end
