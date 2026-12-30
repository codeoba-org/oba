limit 2, per: 60, by: :user
input { string :password, required: true, min: 8 }
run {}
