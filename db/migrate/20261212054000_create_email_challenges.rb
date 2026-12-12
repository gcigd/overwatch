class CreateEmailChallenges < ActiveRecord::Migration[8.1]
  def change
    create_table :email_challenges do |t|
      t.text :email, null: false
      t.string :email_key, null: false
      t.string :challenge_key, null: false
      t.string :otp_key
      t.datetime :expires_at, null: false
      t.datetime :verified_at

      t.timestamps

      t.index :challenge_key, unique: true
      t.index :email_key, unique: true, where: "verified_at IS NULL"
      t.check_constraint "(verified_at IS NULL) = (otp_key IS NOT NULL)", name: "email_challenge_otp_lifecycle"
    end

    create_table :email_challenge_limits do |t|
      t.string :operation, null: false
      t.string :subject_key, null: false
      t.datetime :started_at
      t.datetime :last_used_at
      t.integer :used, null: false, default: 0

      t.timestamps

      t.index [ :operation, :subject_key ], unique: true
    end
  end
end
