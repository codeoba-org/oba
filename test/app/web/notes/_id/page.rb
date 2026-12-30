params { integer :id }
show note: [:id, :text]
load { { note: current_user.notes.find(params.id) } }
