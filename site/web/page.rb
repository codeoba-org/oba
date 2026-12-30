# GET /
access :public

show tents: [{ url: :string, file: :string, code: :string }],
     hello: [{ file: :string, code: :string }],
     box: [{ want: :string, code: :string, doc: :string }],
     source: :string

load do
  { tents: Camp.tents, hello: Camp.hello, box: Camp.box, source: Camp.source }
end
