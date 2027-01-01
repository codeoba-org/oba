class Add < Oba::AI::Tool
  about "Adds numbers"
  input do
    integer :a, required: true, about: "The first number"
    integer :b, default: 1
    object(:note) { string :text, required: true; string :color }
  end
  def call
    raise "a secret detail" if input.a == 13
    "#{input.a + input.b}#{input.note&.text}"
  end
end
