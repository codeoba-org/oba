input { string :email, required: true, format: Oba::EMAIL }
run { redirect "/settings", notice: "ok" }
