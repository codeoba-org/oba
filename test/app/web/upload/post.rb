input { file :avatar, required: true, max_size: "2 MB", types: ["image/png"] }

run do
  Oba.storage.put("avatars/#{current_user.id}.png", input.avatar)
  redirect "/upload", notice: input.avatar.type
end
