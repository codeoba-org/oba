load do
  Doc.all.each_key { add "/docs/#{it}" }
end
