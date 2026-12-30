# GET /notes/:id
access :user

show note: [:id, :text, :created_at]

# Starting from current_user means nobody can open someone else's note.
load do
  { note: current_user.notes.find(params.id) }
end
