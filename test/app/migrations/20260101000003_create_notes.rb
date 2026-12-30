create_table :notes do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.text :text, null: false
  t.timestamps
end
