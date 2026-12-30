# PATCH /api/notes/:id
input do
  string :text, required: true, max: 500
end

show note: [:id, :text, :created_at]

run do
  note = current_user.notes.find(params.id)
  note.update!(text: input.text)
  { note: }
end
