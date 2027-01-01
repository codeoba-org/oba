# Programs that users have connected to an MCP server by logging in. Deleting a grant ends all its tokens.
create_table :oauth_grants do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.text :client_id, null: false
  t.string :name, null: false
  t.string :path, null: false
  t.datetime :created_at, null: false
  t.datetime :last_used_at
end

# Only a hash of each token is stored.
create_table :oauth_tokens do |t|
  t.string :token_hash, null: false, index: { unique: true }
  t.belongs_to :grant, null: false, foreign_key: { to_table: :oauth_grants, on_delete: :cascade }
  t.string :kind, null: false
  t.text :redirect_uri
  t.string :challenge
  t.datetime :expires_at, null: false
  t.datetime :used_at
end
