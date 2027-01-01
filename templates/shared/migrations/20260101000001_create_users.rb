create_table :users do |t|
  t.string :email, null: false, index: { unique: true }
  t.datetime :verified_at
  t.string :password_hash
  t.string :role, null: false, default: "user"
  t.timestamps
end

# Logins from other services, such as Google or GitHub.
create_table :identities do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.string :provider, null: false
  t.string :uid, null: false
  t.datetime :created_at, null: false
  t.index [:provider, :uid], unique: true
end

# Links sent by email. Only a hash of each token is stored, here and below.
create_table :auth_tokens do |t|
  t.string :token_hash, null: false, index: { unique: true }
  t.string :purpose, null: false
  t.string :email, null: false
  t.belongs_to :user, foreign_key: { on_delete: :cascade }
  t.datetime :created_at, null: false
  t.datetime :expires_at, null: false
end

create_table :sessions do |t|
  t.string :token_hash, null: false, index: { unique: true }
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.datetime :created_at, null: false
  t.datetime :confirmed_at, null: false
  t.datetime :expires_at, null: false
end

create_table :api_tokens do |t|
  t.string :token_hash, null: false, index: { unique: true }
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.string :name, null: false
  t.datetime :created_at, null: false
  t.datetime :last_used_at
  t.datetime :expires_at
end
