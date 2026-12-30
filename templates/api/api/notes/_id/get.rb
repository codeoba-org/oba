# GET /api/notes/:id
show note: [:id, :text, :created_at]

# Starting from current_user means nobody can open someone else's note.
run do
  { note: current_user.notes.find(params.id) }
end
