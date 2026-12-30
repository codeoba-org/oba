class CountJob < Oba::Job
  retries 1
  class << self; attr_accessor :total; end

  def call(by)
    raise "bad number" if by.negative?
    self.class.total = self.class.total.to_i + by
  end
end
