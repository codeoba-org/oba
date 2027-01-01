# For the GitHub link in the header.
show stars: :integer?

load do
  { stars: CountStars.latest }
end
