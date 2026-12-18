class Publication < ApplicationRecord
  ATTEMPT_FORMAT = /\A[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/i
  TITLE_LIMIT = 200
  DESCRIPTION_LIMIT = 10_000

  belongs_to :author, class_name: "User", inverse_of: :publications
  belongs_to :channel
  has_many :edit_attempts, class_name: "PublicationEditAttempt"

  scope :recent_first, -> { order(published_at: :desc, id: :desc) }
  scope :before_cursor, ->(time, id) { where("(published_at, id) < (?, ?)", time, id) }

  attr_readonly :author_id, :channel_id, :attempt_id, :content_digest, :published_at
  self.filter_attributes += [:title, :description, :attempt_id, :content_digest]

  normalizes :attempt_id, with: ->(value) { value.downcase }
  normalizes :title, :description, with: ->(value) { value.gsub(/\r\n?/, "\n") }
  validates :attempt_id, format: { with: ATTEMPT_FORMAT }
  validates :title, presence: true, length: { maximum: TITLE_LIMIT }, format: { without: /\0/ }
  validates :description, presence: true, length: { maximum: DESCRIPTION_LIMIT }, format: { without: /\0/ }

  before_create :reserve_attempt
  before_create :assign_publication_metadata
  before_update :record_edit
  after_destroy :preserve_attempt

  def composition_digest
    Digest::SHA256.hexdigest([author_id, attempt_id, channel_id, title, description].to_json)
  end

  private

  def reserve_attempt
    # This key survives deletion, but rolls back with a failed publication.
    PublicationAttempt.create!(author:, attempt_id:)
  end

  def assign_publication_metadata
    self.content_digest = composition_digest
    self.published_at = Time.current
  end

  def record_edit
    self.edited_at = Time.current if will_save_change_to_title? || will_save_change_to_description?
  end

  def preserve_attempt
    # An older process may have published after the migration's backfill.
    PublicationAttempt.insert({ author_id:, attempt_id: })
  end
end
