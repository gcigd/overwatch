require "date"
require "json"
require "uri"

module Overwatch
  module PublishedLegalDocuments
    class InvalidDocuments < StandardError; end

    VERSION_FORMAT = /\A[a-z0-9][a-z0-9._-]{0,63}\z/
    DOMAIN_FORMAT = /\A(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}\z/i
    PLACEHOLDER = /\[legal name of the responsible person or entity\]|\[specify the actual regions[^\]]*\]|the date this final version is published/i

    def self.load(versions, directory:, today: Date.today)
      files = {}
      versions.to_h do |key, version|
        unless VERSION_FORMAT.match?(version.to_s) && !version.include?("draft")
          raise InvalidDocuments, "Select a published version for both legal documents"
        end

        file = files[version] ||= JSON.parse(directory.join("#{version}.json").read)
        [key, document(file, key, version, today)]
      end.freeze
    rescue SystemCallError, JSON::ParserError, KeyError, TypeError
      raise InvalidDocuments, "The selected legal snapshots could not be read"
    end

    def self.document(file, key, version, today)
      raise InvalidDocuments, "The selected legal snapshot is invalid" unless file.is_a?(Hash)

      domain = file.fetch("domain")
      contact = file.fetch("contact")
      unless domain.is_a?(String) && DOMAIN_FORMAT.match?(domain) &&
          contact.is_a?(String) && URI::MailTo::EMAIL_REGEXP.match?(contact)
        raise InvalidDocuments, "The selected legal snapshot needs a domain and contact address"
      end

      entry = file.fetch(key)
      raise InvalidDocuments, "The selected legal document is invalid" unless entry.is_a?(Hash)

      date = entry.fetch("effectiveDate")
      unless date.is_a?(String) && /\A\d{4}-\d{2}-\d{2}\z/.match?(date) && Date.iso8601(date) <= today
        raise InvalidDocuments, "The selected legal documents need effective dates that have arrived"
      end

      sections = entry.fetch("sections")
      unless sections.is_a?(Array) && sections.any? &&
          sections.all? { |section| section.is_a?(Hash) && text?(section["heading"]) && blocks?(section["blocks"]) }
        raise InvalidDocuments, "The selected legal documents need complete text without placeholders"
      end

      { version:, effective_date: date, sections:, links: { contact => "mailto:#{contact}", domain => "https://#{domain}" } }.freeze
    rescue Date::Error
      raise InvalidDocuments, "The selected legal documents need valid effective dates"
    end

    def self.blocks?(blocks)
      blocks.is_a?(Array) && blocks.any? && blocks.all? do |block|
        next false unless block.is_a?(Hash) && block.size == 1

        if block.key?("items")
          items = block.fetch("items")
          items.is_a?(Array) && items.any? && items.all? { |item| text?(item) }
        else
          (block.keys & %w[text subheading]).any? && text?(block.values.first)
        end
      end
    end

    def self.text?(text)
      text.is_a?(String) && !text.strip.empty? && !PLACEHOLDER.match?(text)
    end

    private_class_method :document, :blocks?, :text?
  end
end
