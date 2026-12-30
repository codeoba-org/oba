module Oba
  # Reads a `show` line, which lists everything the browser gets, and turns it into typed fields.
  #
  #   show notes: [:id, :text],                     # a list of Note, because the name is plural
  #        note: [:id, :text, author: [:name]],     # one Note, and one record that belongs to it
  #        latest: many(Post, :title),              # when the name isn't the model's name
  #        subscribed: :boolean, about: :string?,   # any other value. The ? means that it may be nil
  #        totals: { today: :integer }, tags: [:string], pages: :pages
  #
  # The types of a model's columns come from the database. They are read late, because a build has no database.
  class Show
    TYPES = %i[string integer float boolean date time].freeze
    COLUMNS = { text: :string, uuid: :string, enum: :string, bigint: :integer, decimal: :float, datetime: :time, timestamp: :time, timestamptz: :time }.freeze

    Records = Struct.new(:model, :fields, :many, :optional)

    # `many(Post, :title)` and `one(Post, :title, optional: true)` in a `show` line.
    module Words
      def many(model, *columns, **typed) = Records.new(model, [*columns, typed], true, false)
      def one(model, *columns, optional: false, **typed) = Records.new(model, [*columns, typed], false, optional)
    end

    def initialize(file, shape)
      @file = file
      @shape = shape
    end

    def names = @shape.keys

    def fields
      @fields ||= Fields.new.tap { |list| @shape.each { |name, type| add(list, name, type) } }
    end

    private

    # `parent` is the model that a nested name such as author: [...] belongs to.
    def add(list, name, type, parent: nil)
      case type
      when :pages then list.object(name, &Pagination::FIELDS)
      when Symbol then simple(list, name, type)
      when Hash then group(list, :object, name, type)
      when Records then records(list, name, type)
      when Array
        found = records_named(name, type, parent)
        return records(list, name, found) if found
        only = type.first
        next_type = only.is_a?(Symbol) && TYPES.include?(only)
        return list.list(name, of: only) if type.size == 1 && next_type
        return group(list, :list, name, only) if type.size == 1 && only.is_a?(Hash)
        wrong("there is no model for `#{name}`", "Name the model: `#{name}: many(Post, :id, :title)`, or `one(...)` for a single record.")
      else wrong("`#{name}: #{type.inspect}` is not a type", "Use #{TYPES.map(&:inspect).join(", ")}, or a list of columns.")
      end
    end

    def simple(list, name, type)
      plain = type.to_s.delete_suffix("?").to_sym
      wrong("`#{name}: #{type.inspect}` is not a type", "Use #{TYPES.map(&:inspect).join(", ")}, with a ? if it may be nil.") unless TYPES.include?(plain)
      list.public_send(plain, name, optional: type.end_with?("?"))
    end

    def group(list, kind, name, types)
      show = self
      list.public_send(kind, name) { types.each { |key, type| show.send(:add, self, key, type) } }
    end

    def records(list, name, records)
      show = self
      list.public_send(records.many ? :list : :object, name, optional: records.optional) do
        records.fields.each do |field|
          next field.each { |key, type| show.send(:add, self, key, type, parent: records.model) } if field.is_a?(Hash)
          show.send(:column, self, records.model, field)
        end
      end
    end

    def column(list, model, name)
      column = model.columns_hash[name.to_s] or
        wrong("#{model} has no column `#{name}`", "If it is a method, give its type: `#{name}: :string`.")
      type = model.type_for_attribute(name).is_a?(ActiveRecord::Enum::EnumType) ? :string : COLUMNS.fetch(column.type, column.type)
      wrong("the column `#{name}` of #{model} has the type #{column.sql_type}", "Write a method that returns something simpler, and give its type.") unless TYPES.include?(type)
      list.public_send(type, name, optional: column.null)
    end

    # `notes: [...]` is a list of Note and `note: [...]` is one. Inside a record, the model's relations decide.
    def records_named(name, columns, parent)
      if (relation = parent&.reflect_on_association(name))
        may_be_nil = !relation.collection? && !(relation.belongs_to? && parent.columns_hash[relation.foreign_key.to_s]&.null == false)
        return Records.new(relation.klass, columns, relation.collection?, may_be_nil)
      end
      single = name.to_s.singularize
      model = single.camelize.safe_constantize
      return unless model.is_a?(Class) && model < ActiveRecord::Base
      wrong("`#{name}` could be one or many", "Say which: `#{name}: many(#{model}, ...)` or `one(#{model}, ...)`.") if single == name.to_s && single.pluralize == single
      Records.new(model, columns, single != name.to_s, false)
    end

    def wrong(problem, hint) = raise(SetupError.new("The `show` line can't be used", "#{@file}: #{problem}", hint:))
  end
end
