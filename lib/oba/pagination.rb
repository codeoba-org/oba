module Oba
  # Splits a long list into pages.
  #   show notes: [:id, :text], pages: :pages
  #
  #   load do
  #     pages = paginate(current_user.notes.order(id: :desc), per: 20)
  #     { notes: pages.items, pages: }
  #   end
  class Pagination
    FIELDS = proc do
      integer :current
      integer :last
      integer :total
    end

    attr_reader :current, :per

    def initialize(records, page: 1, per: 20)
      @records = records
      @per = per
      @current = page.to_i.clamp(1, last)
    end

    def total = @total ||= @records.count(:all)
    def last = [(total / @per.to_f).ceil, 1].max
    def items = @records.limit(@per).offset((@current - 1) * @per).to_a

    # For feeds and large tables: [items, cursor for the next page or nil]. `after` is the last id seen.
    def self.after(records, after: nil, per: 20, column: :id)
      records = records.where(column => ...after) if after
      items = records.reorder(column => :desc).limit(per + 1).to_a
      more = items.size > per
      items = items.first(per)
      [items, more ? items.last[column] : nil]
    end
  end
end
