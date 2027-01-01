require "bigdecimal"
require "date"
require "time"

module Oba
  # A list of typed fields. Handlers use it in both directions:
  #   parse: untrusted input  -> checked values, or errors
  #   dump:  Ruby objects     -> JSON data with only the listed fields
  class Fields
    class DumpError < StandardError; end

    Field = Struct.new(:name, :type, :options, :children) do
      def required? = options[:required] == true
      def optional? = options[:optional] == true
      def label = name.to_s.tr("_", " ").capitalize
    end

    # What `input`, `params` and `query` return. Only declared fields have a method.
    class Values
      def initialize(data) = @data = data
      def [](name) = @data.fetch(name.to_sym)
      def to_h = @data.transform_values { |v| plain(v) }
      def inspect = "#<input #{@data.keys.join(", ")}>" # never prints values

      private

      def plain(value)
        case value
        when Values then value.to_h
        when Array then value.map { plain(it) }
        else value
        end
      end
    end

    OPTIONS = %i[required optional default min max format in of max_size types about].freeze
    MAX_SAFE_INTEGER = (2**53) - 1
    MAX_ITEMS = 1000


    def initialize(&block)
      @list = []
      instance_eval(&block) if block
      names = @list.map(&:name)
      @values_class = Class.new(Values) { names.each { |n| define_method(n) { @data[n] } } }
    end

    %i[string integer float boolean date time file].each do |type|
      define_method(type) { |name, **options| add(name, type, options) }
    end

    def object(name, **options, &block)
      raise ArgumentError, "object :#{name} needs a block that lists its fields" unless block
      add(name, :object, options, Fields.new(&block))
    end

    def list(name = nil, **options, &block)
      return @list if name.nil?
      unless block || options[:of]
        raise ArgumentError, "list :#{name} needs a block that lists its fields, or a type such as `of: :string`"
      end
      add(name, :list, options, block && Fields.new(&block))
    end

    def names = @list.map(&:name)
    def empty? = @list.empty?
    def files? = @list.any? { it.type == :file }
    def max_upload = @list.select { it.type == :file }.sum { Oba.bytes(it.options.fetch(:max_size, "1 MB")) }

    # Returns [values, errors]. Errors are { field: message } and empty when everything is fine.
    # Input that isn't listed is dropped.
    def parse(input, all_required: false)
      input = {} unless input.is_a?(Hash)
      errors = {}
      values = @list.to_h do |field|
        raw = input.fetch(field.name.to_s) { input[field.name] }
        value, error = parse_field(field, raw, field.required? || (all_required && !field.optional?))
        errors[field.name] = error if error
        [field.name, value]
      end
      [@values_class.new(values), errors]
    end

    # Reads the listed fields from a hash or an object. Raises if one is missing or has the wrong type.
    def dump(source, path = "props")
      @list.to_h { |field| [field.name, dump_value(field, read(source, field, path), "#{path}.#{field.name}")] }
    end

    def to_typescript(indent = "", input: false)
      return "Record<string, never>" if @list.empty?
      body = @list.map do |f|
        may_miss = input && !f.required?
        "#{indent}  #{f.name}#{"?" if may_miss}: #{ts_type(f, indent + "  ", input)}#{" | null" if f.optional? || may_miss}"
      end
      "{\n#{body.join("\n")}\n#{indent}}"
    end

    # A JSON Schema for typed AI answers and tools. Both providers want every field listed as required.
    # MCP doesn't: with `all_required: false`, a field without `required: true` may be left out.
    def to_json_schema(all_required: true)
      required = all_required ? @list : @list.select { it.required? && !it.options.key?(:default) }
      { type: "object", properties: @list.to_h { [it.name, schema(it, all_required)] }, required: required.map { it.name.to_s }, additionalProperties: false }
    end

    private

    def schema(field, all_required)
      type = case field.type
      when :string, :file then { type: "string" }
      when :date then { type: "string", format: "date" }
      when :time then { type: "string", format: "date-time" }
      when :integer then { type: "integer" }
      when :float then { type: "number" }
      when :boolean then { type: "boolean" }
      when :object then field.children.to_json_schema(all_required:)
      when :list then { type: "array", items: field.children ? field.children.to_json_schema(all_required:) : schema(Field.new(:x, field.options[:of], {}), all_required) }
      end
      type = type.merge(enum: field.options[:in]) if field.options[:in]
      type = type.merge(description: field.options[:about]) if field.options[:about]
      field.optional? ? { anyOf: [type, { type: "null" }] } : type
    end

    def add(name, type, options, children = nil)
      unknown = options.keys - OPTIONS
      raise ArgumentError, "#{type} :#{name} has an unknown option: #{unknown.join(", ")}" if unknown.any?
      raise ArgumentError, "the field :#{name} is listed twice" if @list.any? { it.name == name.to_sym }
      @list << Field.new(name.to_sym, type, options, children)
    end

    # --- input ---

    def parse_field(field, raw, required)
      raw = nil if raw == "" && field.type != :string
      if raw.nil? || (raw.is_a?(String) && required && raw.strip.empty?)
        return [field.options[:default], nil] if field.options.key?(:default)
        return [false, nil] if field.type == :boolean && !field.optional?
        return [nil, message(field, :required)] if required
        return [field.type == :list ? [] : nil, nil] if raw.nil?
      end
      value = convert(field, raw)
      return [nil, message(field, value.first, **(value.last || {}))] if value.is_a?(Failure)
      error = rule_error(field, value)
      error ? [nil, error] : [value, nil]
    end

    Failure = Struct.new(:first, :last)

    def convert(field, raw)
      bad = Failure.new(:invalid)
      case field.type
      when :string
        raw = raw.to_s if raw.is_a?(Integer) || raw.is_a?(Float)
        return bad unless raw.is_a?(String)
        raw = raw.dup.force_encoding(Encoding::UTF_8)
        raw.valid_encoding? && !raw.include?("\0") ? raw : bad
      when :integer
        return raw if raw.is_a?(Integer) && raw.abs < 2**63
        text = raw.to_s
        text.match?(/\A-?\d{1,18}\z/) ? text.to_i : Failure.new(:number)
      when :float
        return raw.to_f if raw.is_a?(Integer) || raw.is_a?(Float)
        raw.to_s.match?(/\A-?\d+(\.\d+)?\z/) ? raw.to_f : Failure.new(:number)
      when :boolean
        return true if [true, "true", "on", "1", 1].include?(raw)
        [false, "false", "off", "0", 0].include?(raw) ? false : bad
      when :date then Date.iso8601(raw.to_s)
      when :time then parse_time(raw.to_s)
      when :file then raw.is_a?(Upload) ? raw : bad
      when :object
        return bad unless raw.is_a?(Hash)
        value, errors = field.children.parse(raw)
        errors.empty? ? value : Failure.new(:nested, { text: errors.values.first })
      when :list then convert_list(field, raw)
      end
    rescue ArgumentError
      Failure.new(:invalid)
    end

    def convert_list(field, raw)
      raw = raw.values if raw.is_a?(Hash) && raw.keys.all? { it.to_s.match?(/\A\d+\z/) } # list[0]=a from HTML forms
      return Failure.new(:invalid) unless raw.is_a?(Array)
      return Failure.new(:too_many, { count: MAX_ITEMS }) if raw.size > (field.options[:max] || MAX_ITEMS)
      item = Field.new(field.name, field.options[:of] || :object, {}, field.children)
      raw.map do |entry|
        value = convert(item, entry)
        return value if value.is_a?(Failure)
        value
      end
    end

    def parse_time(text)
      # Times without a zone, such as those from <input type="datetime-local">, are read as UTC.
      zoned = text.match?(/(Z|[+-]\d\d:?\d\d)\z/)
      text += ":00" if text.match?(/T\d\d:\d\d\z/)
      Time.iso8601(zoned ? text : "#{text}Z").utc
    end

    def rule_error(field, value)
      o = field.options
      case field.type
      when :string
        return nil if value.empty? && !field.required?
        return message(field, :too_short, count: o[:min]) if o[:min] && value.length < o[:min]
        return message(field, :too_long, count: o[:max]) if o[:max] && value.length > o[:max]
        return message(field, :invalid) if o[:format] && !value.match?(o[:format])
      when :integer, :float
        return message(field, :too_small, count: o[:min]) if o[:min] && value < o[:min]
        return message(field, :too_big, count: o[:max]) if o[:max] && value > o[:max]
      when :list
        return message(field, :too_few, count: o[:min]) if o[:min] && value.size < o[:min]
      when :file
        limit = o.fetch(:max_size, "1 MB")
        return message(field, :file_too_big, size: limit) if value.size > Oba.bytes(limit)
        return message(field, :file_type) if o[:types] && !o[:types].include?(value.type)
      end
      message(field, :not_in_list) if o[:in] && !o[:in].include?(value)
    end

    def message(field, key, **values)
      return "#{field.label}: #{values[:text]}" if key == :nested
      I18n.t("oba.errors.#{key}", field: I18n.t("fields.#{field.name}", default: field.label), **values)
    end

    # --- output ---

    def read(source, field, path)
      name = field.name
      if source.is_a?(Hash)
        return source[name] if source.key?(name)
        return source[name.to_s] if source.key?(name.to_s)
      elsif source.is_a?(Values)
        return source[name]
      elsif source.respond_to?(name)
        return source.public_send(name)
      end
      # `verified: :boolean` may be a method called `verified?`.
      return source.public_send(:"#{name}?") if field.type == :boolean && !source.is_a?(Hash) && source.respond_to?(:"#{name}?")
      return nil if field.optional?
      raise DumpError, "#{path}.#{name} is missing. Return it from `load` or `run`, or take it out of the `show` line."
    end

    def dump_value(field, value, path)
      if value.nil?
        return nil if field.optional?
        raise DumpError, "#{path} is nil. Return a value, or allow nil: #{field.name}: #{field.children ? "one(Model, ..., optional: true)" : ":#{field.type}?"}"
      end
      case field.type
      when :string then return value.to_s if value.is_a?(String) || value.is_a?(Symbol)
      when :integer
        if value.is_a?(Integer)
          return value if value.abs <= MAX_SAFE_INTEGER
          raise DumpError, "#{path} is too large for JavaScript. Send it as a string."
        end
      when :float then return value.to_f if value.is_a?(Integer) || value.is_a?(Float) || value.is_a?(BigDecimal)
      when :boolean then return value if value == true || value == false
      when :date then return value.strftime("%Y-%m-%d") if value.respond_to?(:strftime)
      when :time then return value.to_time.utc.iso8601(3) if value.is_a?(Time) || value.is_a?(DateTime)
      when :object then return field.children.dump(value, path)
      when :list
        if value.respond_to?(:map) && !value.is_a?(Hash)
          item = Field.new(field.name, field.options[:of] || :object, {}, field.children)
          return value.each_with_index.map { |entry, i| dump_value(item, entry, "#{path}[#{i}]") }
        end
      end
      raise DumpError, "#{path} should be #{field.type}, but it is #{value.class}."
    end

    def ts_type(field, indent, input)
      return field.options[:in].map(&:to_json).join(" | ") if field.options[:in] && field.type == :string
      case field.type
      when :string, :date, :time then "string"
      when :integer, :float then "number"
      when :boolean then "boolean"
      when :file then "File"
      when :object then field.children.to_typescript(indent, input:)
      when :list
        inner = field.children ? field.children.to_typescript(indent, input:) : ts_type(Field.new(:x, field.options[:of], {}), indent, input)
        "Array<#{inner}>"
      end
    end
  end

  # A file sent by the browser. The type comes from the content, not from what the browser says.
  class Upload
    attr_reader :name, :size, :tempfile

    def initialize(tempfile:, name:)
      @tempfile = tempfile
      @name = File.basename(name.to_s.tr("\\", "/")).gsub(/[^\w.\- ]/, "_")
      @size = tempfile.size
    end

    def type = @type ||= Marcel::MimeType.for(@tempfile.tap(&:rewind))
    def path = @tempfile.path
    def read = @tempfile.tap(&:rewind).read
  end
end
