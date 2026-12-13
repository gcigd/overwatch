# frozen_string_literal: true

class LegalDocument < Data.define(:key, :version, :title, :effective_date, :sections)
  CURRENT_VERSIONS = {
    "terms" => "lumetral-draft-v3",
    "privacy" => "lumetral-draft-v3"
  }.freeze

  def self.current_versions
    CURRENT_VERSIONS
  end

  def self.current_documents
    drafts = {}
    current_versions.to_h do |key, version|
      drafts[version] ||= JSON.parse(Rails.root.join("config/legal_drafts/en", "#{version}.json").read)
      text = drafts.fetch(version).fetch(key)

      [ key, new(key:, version:, title: text.fetch("title"),
        effective_date: text.fetch("effectiveDate"), sections: text.fetch("sections")) ]
    end
  end
end
