# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_19_054000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "channel_memberships", force: :cascade do |t|
    t.bigint "channel_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["channel_id", "user_id"], name: "index_channel_memberships_on_channel_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_channel_memberships_on_user_id"
  end

  create_table "channels", force: :cascade do |t|
    t.bigint "owner_id", null: false
    t.text "name", null: false
    t.text "description", null: false
    t.string "slug", limit: 48, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at", "id"], name: "index_channels_on_directory_order", order: { created_at: :desc }
    t.index ["owner_id", "created_at"], name: "index_channels_on_owner_id_and_created_at"
    t.index ["slug"], name: "index_channels_on_slug", unique: true
    t.check_constraint "char_length(slug::text) >= 3 AND slug::text ~ '^[a-z][a-z0-9]*(-[a-z0-9]+)*$'::text", name: "channels_slug_format"
  end

  create_table "email_challenge_limits", force: :cascade do |t|
    t.string "operation", null: false
    t.string "subject_key", null: false
    t.datetime "started_at"
    t.datetime "last_used_at"
    t.integer "used", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["operation", "subject_key"], name: "index_email_challenge_limits_on_operation_and_subject_key", unique: true
  end

  create_table "email_challenges", force: :cascade do |t|
    t.text "email", null: false
    t.string "email_key", null: false
    t.string "challenge_key", null: false
    t.string "otp_key"
    t.datetime "expires_at", null: false
    t.datetime "verified_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["challenge_key"], name: "index_email_challenges_on_challenge_key", unique: true
    t.index ["email_key"], name: "index_email_challenges_on_email_key", unique: true, where: "(verified_at IS NULL)"
    t.check_constraint "(verified_at IS NULL) = (otp_key IS NOT NULL)", name: "email_challenge_otp_lifecycle"
  end

  create_table "legal_acceptances", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "document", null: false
    t.string "version", null: false
    t.datetime "accepted_at", null: false
    t.index ["user_id", "document"], name: "index_legal_acceptances_on_user_id_and_document", unique: true
    t.check_constraint "document::text = ANY (ARRAY['terms'::character varying, 'privacy'::character varying]::text[])", name: "legal_acceptances_document"
  end

  create_table "publication_attempts", primary_key: ["author_id", "attempt_id"], force: :cascade do |t|
    t.bigint "author_id", null: false
    t.uuid "attempt_id", null: false
  end

  create_table "publication_edit_attempts", primary_key: ["publication_id", "attempt_id"], force: :cascade do |t|
    t.uuid "publication_id", null: false
    t.uuid "attempt_id", null: false
    t.string "content_digest", limit: 64, null: false
  end

  create_table "publications", id: :uuid, default: -> { "gen_random_uuid()" }, force: :cascade do |t|
    t.bigint "author_id", null: false
    t.bigint "channel_id", null: false
    t.uuid "attempt_id", null: false
    t.string "content_digest", limit: 64, null: false
    t.text "title", null: false
    t.text "description", null: false
    t.datetime "published_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "lock_version", default: 0, null: false
    t.datetime "edited_at"
    t.index ["author_id", "attempt_id"], name: "index_publications_on_author_id_and_attempt_id", unique: true
    t.index ["channel_id", "published_at", "id"], name: "index_publications_on_channel_feed_order", order: { published_at: :desc, id: :desc }
    t.index ["channel_id"], name: "index_publications_on_channel_id"
    t.index ["published_at", "id"], name: "index_publications_on_feed_order", order: :desc
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token_key"], name: "index_sessions_on_token_key", unique: true
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "turnstile_redemptions", primary_key: "token_digest", id: :string, force: :cascade do |t|
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_turnstile_redemptions_on_created_at"
  end

  create_table "users", force: :cascade do |t|
    t.text "email", null: false
    t.string "email_key", null: false
    t.string "username", limit: 24, null: false
    t.datetime "age_confirmed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_key"], name: "index_users_on_email_key", unique: true
    t.index ["username"], name: "index_users_on_username", unique: true
    t.check_constraint "username::text ~ '^[a-z][a-z0-9_]{2,23}$'::text", name: "users_username_format"
  end

  add_foreign_key "channel_memberships", "channels"
  add_foreign_key "channel_memberships", "users"
  add_foreign_key "channels", "users", column: "owner_id"
  add_foreign_key "legal_acceptances", "users"
  add_foreign_key "publication_attempts", "users", column: "author_id", on_delete: :cascade
  add_foreign_key "publication_edit_attempts", "publications", on_delete: :cascade
  add_foreign_key "publications", "channels"
  add_foreign_key "publications", "users", column: "author_id"
  add_foreign_key "sessions", "users"
end
