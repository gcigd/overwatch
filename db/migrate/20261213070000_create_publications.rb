class CreatePublications < ActiveRecord::Migration[8.1]
  def change
    create_table :publications, id: :uuid do |t|
      t.references :author, null: false, foreign_key: { to_table: :users }, index: false
      t.references :channel, null: false, foreign_key: true
      t.uuid :attempt_id, null: false
      t.string :content_digest, limit: 64, null: false
      t.text :title, null: false
      t.text :description, null: false
      t.datetime :published_at, null: false
      t.timestamps
      t.index [:author_id, :attempt_id], unique: true
    end
  end
end
