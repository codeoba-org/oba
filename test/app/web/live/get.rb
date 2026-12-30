kind :live
access :public
query { string :room, required: true }
listen { "room:#{query.room}" }
