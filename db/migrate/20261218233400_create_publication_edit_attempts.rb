class CreatePublicationEditAttempts < ActiveRecord::Migration[8.1]
  def change
    create_table :publication_edit_attempts, primary_key: [:publication_id, :attempt_id] do |t|
      t.references :publication, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.uuid :attempt_id, null: false
      t.string :content_digest, limit: 64, null: false
    end
  end
end
