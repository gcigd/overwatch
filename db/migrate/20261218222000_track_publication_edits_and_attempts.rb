class TrackPublicationEditsAndAttempts < ActiveRecord::Migration[8.1]
  def change
    add_column :publications, :lock_version, :integer, default: 0, null: false
    add_column :publications, :edited_at, :datetime

    create_table :publication_attempts, primary_key: [:author_id, :attempt_id] do |t|
      t.references :author, null: false, index: false, foreign_key: { to_table: :users, on_delete: :cascade }
      t.uuid :attempt_id, null: false
    end

    reversible do |direction|
      direction.up do
        execute <<~SQL
          INSERT INTO publication_attempts (author_id, attempt_id)
          SELECT author_id, attempt_id FROM publications
        SQL
      end
    end
  end
end
