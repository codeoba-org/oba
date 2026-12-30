# GET /docs/forms/markdown, for AI tools
access :public

run do
  doc = Doc.find(params.page) or not_found
  header "x-robots-tag", "noindex" # the page itself should be found, not this copy
  text doc.markdown, type: "text/markdown; charset=utf-8"
end
