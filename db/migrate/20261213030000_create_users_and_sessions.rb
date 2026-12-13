class CreateUsersAndSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      t.text :email, null: false
      t.string :email_key, null: false
      t.string :username, limit: 24, null: false
      t.datetime :age_confirmed_at, null: false
      t.timestamps

      t.index :email_key, unique: true
      t.index :username, unique: true
      t.check_constraint "username ~ '^[a-z][a-z0-9_]{2,23}$'", name: "users_username_format"
    end

    create_table :legal_acceptances do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.string :document, null: false
      t.string :version, null: false
      t.datetime :accepted_at, null: false

      t.index [ :user_id, :document ], unique: true
      t.check_constraint "document IN ('terms', 'privacy')", name: "legal_acceptances_document"
    end

    create_table :sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token_key, null: false
      t.datetime :expires_at, null: false
      t.timestamps

      t.index :token_key, unique: true
    end
  end
end
