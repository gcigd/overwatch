class CreateTurnstileRedemptions < ActiveRecord::Migration[8.1]
  def change
    create_table :turnstile_redemptions, id: :string, primary_key: :token_digest do |t|
      t.datetime :created_at, null: false, index: true
    end
  end
end
