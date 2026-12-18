module PublicationContactWarning
  EMAIL = %r{\A[a-z0-9.!\#$%&'*+/=?^_`{|}~-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+\z}i

  def self.detected?(publication)
    text = [publication.title, publication.description].join("\n")

    text.split(/[[:space:]<>()\[\],;:"]+/).any? do |token|
      token.length <= 320 && token.sub(/[.!?]+\z/, "").match?(EMAIL)
    end || text.scan(/[+0-9(). -]+/).any? do |run|
      number = run.strip
      run.length <= 64 && (10..15).cover?(number.count("0-9")) &&
        (number.start_with?("+") || number.match?(/[(). -]/))
    end
  end

  def self.issue(publication)
    verifier.generate(publication.composition_digest, purpose: purpose(publication), expires_in: 10.minutes)
  end

  def self.confirmed?(publication, token)
    verifier.verified(token, purpose: purpose(publication)) == publication.composition_digest
  end

  def self.purpose(publication)
    "edit:#{publication.id}:#{publication.lock_version}" if publication.persisted?
  end

  def self.verifier
    Rails.application.message_verifier(:publication_contact_warning)
  end
  private_class_method :purpose, :verifier
end
