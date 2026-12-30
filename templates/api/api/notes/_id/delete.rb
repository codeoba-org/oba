# DELETE /api/notes/:id
run do
  current_user.notes.find(params.id).destroy!
end
