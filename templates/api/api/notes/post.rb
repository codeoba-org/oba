# POST /api/notes
status 201

input do
  string :text, required: true, max: 500
end

show note: [:id, :text, :created_at]

run do
  { note: current_user.notes.create!(text: input.text) }
end
