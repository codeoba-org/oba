run do
  current_user.notes.find(params.id).destroy!
  redirect "/notes"
end
