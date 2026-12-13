class CreateChannelsAndMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :channels do |t|
      t.references :owner, null: false, foreign_key: { to_table: :users }, index: false
      t.text :name, null: false
      t.text :description, null: false
      t.string :slug, null: false, limit: 48
      t.timestamps

      t.index :slug, unique: true
      t.index [:owner_id, :created_at]
      t.check_constraint "char_length(slug) >= 3 AND slug ~ '^[a-z][a-z0-9]*(-[a-z0-9]+)*$'",
        name: "channels_slug_format"
    end

    create_table :channel_memberships do |t|
      t.references :channel, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.timestamps

      t.index [:channel_id, :user_id], unique: true
    end
  end
end
