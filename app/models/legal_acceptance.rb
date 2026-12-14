# frozen_string_literal: true

class LegalAcceptance < ApplicationRecord
  CURRENT_VERSION = "lumetral-v2"
  CURRENT_VERSIONS = { "terms" => CURRENT_VERSION, "privacy" => CURRENT_VERSION }.freeze

  belongs_to :user

  attr_readonly :user_id, :document, :version, :accepted_at

  validates :document, inclusion: { in: %w[terms privacy] }
  validates :version, :accepted_at, presence: true
end
