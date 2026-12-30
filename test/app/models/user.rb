class User < ActiveRecord::Base
  has_many :notes
  def verified? = verified_at.present?
end
