# frozen_string_literal: true

class LegalDocument < Data.define(:key, :version, :effective_date, :sections, :draft, :links)
  DRAFT_VERSIONS = {
    "terms" => "lumetral-draft-v3",
    "privacy" => "lumetral-draft-v3"
  }.freeze

  def self.current_versions
    return DRAFT_VERSIONS if Rails.env.local?

    Rails.configuration.x.lumetral.published_documents.transform_values { |document| document.fetch(:version) }
  end

  def self.current_documents
    unless Rails.env.local?
      return Rails.configuration.x.lumetral.published_documents.to_h do |key, document|
        [key, new(key:, draft: false, **document)]
      end
    end

    drafts = {}
    DRAFT_VERSIONS.to_h do |key, version|
      drafts[version] ||= JSON.parse(Rails.root.join("config/legal_drafts/en", "#{version}.json").read)
      text = drafts.fetch(version).fetch(key)

      [key, new(key:, version:, effective_date: text.fetch("effectiveDate"), sections: text.fetch("sections"), draft: true, links: {})]
    end
  end
end
