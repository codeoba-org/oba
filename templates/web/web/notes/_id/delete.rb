# DELETE /notes/:id
access :user

run do
  current_user.notes.find(params.id).destroy!
  redirect "/notes", notice: "Note deleted"
end
