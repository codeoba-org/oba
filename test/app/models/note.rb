class Note < ActiveRecord::Base
  belongs_to :user
  validates :text, exclusion: { in: ["forbidden"] }
end
