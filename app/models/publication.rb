class Publication < ApplicationRecord
  ATTEMPT_FORMAT = /\A[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/i
  TITLE_LIMIT = 200
  DESCRIPTION_LIMIT = 10_000

  belongs_to :author, class_name: "User", inverse_of: :publications
  belongs_to :channel

  scope :recent_first, -> { order(published_at: :desc, id: :desc) }
  scope :before_cursor, ->(time, id) { where("(published_at, id) < (?, ?)", time, id) }

  attr_readonly :author_id, :channel_id, :attempt_id, :content_digest, :published_at
  self.filter_attributes += [:title, :description, :attempt_id, :content_digest]

  normalizes :attempt_id, with: ->(value) { value.downcase }
  normalizes :title, :description, with: ->(value) { value.gsub(/\r\n?/, "\n") }
  validates :attempt_id, format: { with: ATTEMPT_FORMAT }
  validates :title, presence: true, length: { maximum: TITLE_LIMIT }, format: { without: /\0/ }
  validates :description, presence: true, length: { maximum: DESCRIPTION_LIMIT }, format: { without: /\0/ }

  before_create :assign_publication_metadata

  def composition_digest
    Digest::SHA256.hexdigest([author_id, attempt_id, channel_id, title, description].to_json)
  end

  private

  def assign_publication_metadata
    self.content_digest = composition_digest
    self.published_at = Time.current
  end
end
