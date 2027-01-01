# Copied from the payment provider by webhooks. Don't change these rows yourself.
create_table :payment_customers do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.string :provider, null: false
  t.string :uid, null: false
  t.index [:provider, :uid], unique: true
  t.index [:provider, :user_id], unique: true
end

create_table :subscriptions, id: :string do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.string :provider, null: false
  t.string :plan, null: false
  t.string :status, null: false
  t.datetime :renews_at
  t.datetime :ends_at
  t.datetime :synced_at, null: false
end

create_table :payment_events, id: :string do |t|
  t.datetime :created_at, null: false
end
