class Channel < ApplicationRecord
  SLUG_FORMAT = /\A[a-z][a-z0-9]*(?:-[a-z0-9]+)*\z/
  MIN_SLUG_LENGTH = 3
  MAX_SLUG_LENGTH = 48
  MONTHLY_LIMIT = 2

  belongs_to :owner, class_name: "User", inverse_of: :owned_channels
  has_many :channel_memberships, inverse_of: :channel

  scope :directory_order, -> { order(created_at: :desc, id: :asc) }
  scope :before_cursor, ->(time, id) { where("created_at <= ? AND (created_at < ? OR id > ?)", time, time, id) }

  attr_readonly :slug, :owner_id, :created_at
  normalizes :name, :description, with: ->(value) { value.strip }

  validates :name, :description, presence: true, format: { without: /\0/, allow_blank: true }
  validates :slug, length: { in: MIN_SLUG_LENGTH..MAX_SLUG_LENGTH },
    format: { with: SLUG_FORMAT }, uniqueness: true

  before_create :reserve_monthly_creation
  after_create :add_owner_membership

  def self.valid_slug?(value)
    value.is_a?(String) && value.length.between?(MIN_SLUG_LENGTH, MAX_SLUG_LENGTH) && SLUG_FORMAT.match?(value)
  end

  private

  def reserve_monthly_creation
    # The save transaction keeps the account locked through both inserts.
    owner.lock!
    now = Time.current.utc
    self.created_at = now
    month_start = now.beginning_of_month
    if owner.owned_channels.where(created_at: month_start...month_start.next_month).count >= MONTHLY_LIMIT
      errors.add(:base, :monthly_limit)
      throw :abort
    end
  end

  def add_owner_membership
    channel_memberships.create!(user: owner)
  rescue ActiveRecord::RecordInvalid
    errors.add(:base, :creation_failed)
    raise
  end
end
