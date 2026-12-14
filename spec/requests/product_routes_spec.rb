require "rails_helper"

RSpec.describe "Retired product routes", type: :request do
  it "returns 404 for old links, forms, and local JSON endpoints" do
    %w[/en/access /en/channels/river-watch /en/legal/terms].each do |path|
      get path
      expect(response).to have_http_status(:not_found)
    end

    %w[/en/access /en/onboarding /en/channels/river-watch/join /en/events/create/new
      /email_challenges /email_challenges/verify].each do |path|
      post path
      expect(response).to have_http_status(:not_found)
    end

    delete "/en/session"
    expect(response).to have_http_status(:not_found)
  end
end
