require "rails_helper"

RSpec.describe Overwatch::HerokuRequest do
  let(:secure_app) { ActionDispatch::SSL.new(->(_env) { [200, {}, []] }) }
  let(:client) { Rack::MockRequest.new(described_class.new(secure_app)) }

  before { allow(Rails.configuration.x.lumetral).to receive(:trust_heroku_router).and_return(true) }

  it "redirects unsecured requests before running the app" do
    response = client.get("http://lumetral.com/en/access", {
      "HTTP_X_FORWARDED_PROTO" => "http", "HTTP_X_FORWARDED_SSL" => "on",
      "HTTP_FORWARDED" => "proto=https", "HTTP_X_FORWARDED_SCHEME" => "https"
    })

    expect(response.status).to eq(301)
    expect(response["location"]).to eq("https://lumetral.com/en/access")
  end

  it "passes HTTPS terminated by the router to the app with HSTS" do
    response = client.get("http://lumetral.com/en/access", "HTTP_X_FORWARDED_PROTO" => "https")

    expect(response.status).to eq(200)
    expect(response["strict-transport-security"]).to include("max-age=")
  end
end
