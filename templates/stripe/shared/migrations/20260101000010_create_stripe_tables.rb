# Copied from Stripe by webhooks. Don't change these rows yourself.
create_table :stripe_customers, id: :string do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
end

create_table :subscriptions, id: :string do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.string :plan, null: false
  t.string :status, null: false
  t.datetime :renews_at
  t.datetime :ends_at
  t.datetime :synced_at, null: false
end

create_table :stripe_events, id: :string do |t|
  t.datetime :created_at, null: false
end
