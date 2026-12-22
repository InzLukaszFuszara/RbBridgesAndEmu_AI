# frozen_string_literal: true

module RbROS2Emulator
  # Conversion of field values, one object per field type. Every codec has
  #
  # - +default+: the value of a new message,
  # - <tt>copy(value)</tt>: an independent value converted as ROS 2 would convert it,
  # - <tt>write(value, writer)</tt> and <tt>read(reader)</tt>: CDR, the format of the ROS 2 network.
  module Codecs
    # A number stored in +size+ bytes; +directive+ is its little-endian String#pack code.
    class Number
      attr_reader :size, :directive

      def initialize(directive, size, range = nil)
        @directive = directive
        @size = size
        @range = range
      end

      def default = @range ? 0 : 0.0
      def copy(value) = copy_all([value]).first
      def write(value, writer) = writer.pack(copy_all([value]), directive, size)
      def read(reader) = reader.unpack(directive, size, 1).first

      # Packing checks the types and rounds to the precision of the field.
      def copy_all(values)
        check_range(values) if @range
        values.pack("#{directive}*").unpack("#{directive}*")
      end

      def write_all(values, writer)
        check_range(values) if @range
        writer.pack(values, directive, size)
      end

      def read_all(reader, count) = reader.unpack(directive, size, count)

      private

      def check_range(values)
        return if values.empty?

        values.minmax.each do |value|
          next if @range.cover?(value.to_i)
          raise RangeError, 'negative value' if value.negative? && @range.begin.zero?

          raise RangeError, "#{value.to_i} out of range"
        end
      rescue NoMethodError, ArgumentError
        raise TypeError, 'no implicit conversion into Integer'
      end
    end

    # Methods of the codecs that convert arrays element by element.
    module Elementwise
      def copy_all(values) = values.map { |value| copy(value) }
      def write_all(values, writer) = values.each { |value| write(value, writer) }
      def read_all(reader, count) = Array.new(count) { read(reader) }
    end

    # Truth value stored in one byte.
    class Boolean
      include Elementwise

      def default = false
      def copy(value) = value ? true : false
      def write(value, writer) = writer.pack([value ? 1 : 0], 'C', 1)
      def read(reader) = reader.unpack('C', 1, 1).first == 1
    end

    # UTF-8 text.
    class Text
      include Elementwise

      def default = +''
      def copy(value) = value.is_a?(String) ? value.dup : String(value)
      def write(value, writer) = writer.text(String(value))
      def read(reader) = reader.text
    end

    # Text of UTF-16 characters, which only typed messages can carry.
    class WideText < Text
      def write(_value, _writer) = raise(UnsupportedError, 'serialization of wstring')
      def read(_reader) = raise(UnsupportedError, 'deserialization of wstring')
    end

    # A nested message.
    class Nested
      include Elementwise

      def initialize(type_name)
        @type_name = type_name
      end

      def type = @type ||= Message.load(@type_name)
      def default = type.new
      def copy(value) = type.coerce(value).copy
      def write(value, writer) = type.coerce(value).write(writer)
      def read(reader) = type.read(reader)
    end

    # An array of +size+ elements, or of any size when +size+ is zero. +bounded+ makes +size+ a limit.
    class Sequence
      def initialize(name, element, size, bounded)
        @name = name
        @element = element
        @size = size
        @fixed = size.positive? && !bounded
      end

      def default = @fixed ? Array.new(@size) { @element.default } : []
      def copy(value) = @element.copy_all(check(value))

      def write(value, writer)
        check(value)
        writer.pack([value.size], 'L<', 4) unless @fixed
        @element.write_all(value, writer)
      end

      def read(reader) = @element.read_all(reader, @fixed ? @size : reader.unpack('L<', 4, 1).first)

      private

      def check(value)
        raise TypeError, "wrong argument type #{value.class} (expected Array)" unless value.is_a?(Array)
        return value if @size.zero? || value.size == @size || (!@fixed && value.size < @size)

        raise ArgumentError, "#{@name}: #{@fixed ? 'expected' : 'at most'} #{@size} elements, got #{value.size}"
      end
    end

    # Name used by RbROS2::Message::Field and the codec of every primitive type.
    PRIMITIVES = {
      'bool' => [:boolean, Boolean.new],
      'byte' => [:octet, Number.new('C', 1, 0..0xFF)],
      'char' => [:uint8, Number.new('C', 1, 0..0xFF)],
      'uint8' => [:uint8, Number.new('C', 1, 0..0xFF)],
      'int8' => [:int8, Number.new('c', 1, -0x80..0x7F)],
      'uint16' => [:uint16, Number.new('S<', 2, 0..0xFFFF)],
      'int16' => [:int16, Number.new('s<', 2, -0x8000..0x7FFF)],
      'uint32' => [:uint32, Number.new('L<', 4, 0..0xFFFF_FFFF)],
      'int32' => [:int32, Number.new('l<', 4, -0x8000_0000..0x7FFF_FFFF)],
      'uint64' => [:uint64, Number.new('Q<', 8, 0..0xFFFF_FFFF_FFFF_FFFF)],
      'int64' => [:int64, Number.new('q<', 8, -0x8000_0000_0000_0000..0x7FFF_FFFF_FFFF_FFFF)],
      'float32' => [:float, Number.new('e', 4)],
      'float64' => [:double, Number.new('E', 8)],
      'string' => [:string, Text.new],
      'wstring' => [:wstring, WideText.new]
    }.freeze
  end
end
