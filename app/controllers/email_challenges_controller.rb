class EmailChallengesController < ApplicationController
  before_action :no_store
  after_action :verify_authorized

  rescue_from ActionDispatch::Http::Parameters::ParseError, with: :malformed_request

  def create
    authorize EmailChallenge

    result = EmailChallenge.request_code(request.request_parameters["email"])
    render_result(result, :challenge_token, :created)
  end

  def verify
    authorize EmailChallenge

    input = request.request_parameters
    result = EmailChallenge.verify_code(input["challenge_token"], input["otp"])
    render_result(result, :verification_token, :ok)
  end

  private

  def pundit_user
    nil
  end

  def malformed_request
    no_store
    render json: { error: "invalid_challenge" }, status: :bad_request
  end

  def render_result(result, token_name, success_status)
    case result
    when :limited
      render json: { error: "rate_limited" }, status: :too_many_requests
    when :invalid
      render json: { error: "invalid_challenge" }, status: :unprocessable_content
    when :unavailable
      render json: { error: "delivery_unavailable" }, status: :service_unavailable
    else
      render json: { token_name => result }, status: success_status
    end
  end
end
