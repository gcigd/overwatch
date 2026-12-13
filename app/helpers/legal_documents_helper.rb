# frozen_string_literal: true

module LegalDocumentsHelper
  REVIEW_VALUES = {
    "[legal name of the responsible person or entity]" => "Lumetral Example Operator (synthetic)",
    "[Legal name of the responsible person or entity]" => "Lumetral Example Operator (synthetic)",
    "[Specify the actual regions for the application, database, images, backups and email.]" =>
      "For this synthetic review, the application, database, images, backups and email use Example Region.",
    "The date this final version is published." => "January 1, 2000 (synthetic review date).",
    "contacto@lumetral.com" => "contact@lumetral.example",
    "lumetral.com" => "lumetral.example"
  }.freeze
  REVIEW_LINKS = {
    "contact@lumetral.example" => "mailto:contact@lumetral.example",
    "lumetral.example" => "https://lumetral.example"
  }.freeze

  def legal_document_name(document)
    t("legal.document_names.#{document.key}")
  end

  def legal_review_text(text)
    review_text = text.gsub(Regexp.union(REVIEW_VALUES.keys), REVIEW_VALUES)

    safe_join(review_text.split(/(\*\*[^*]+\*\*)/).map do |part|
      if part.start_with?("**")
        tag.strong(legal_inline_links(part[2...-2]))
      else
        legal_inline_links(part)
      end
    end)
  end

  private

  def legal_inline_links(text)
    safe_join(text.split(/(#{Regexp.union(REVIEW_LINKS.keys)})/).map do |part|
      href = REVIEW_LINKS[part]
      href ? link_to(part, href, class: "wrap-break-word underline") : part
    end)
  end
end
