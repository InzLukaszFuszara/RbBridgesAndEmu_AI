# frozen_string_literal: true

module RbROS2Emulator
  # Common Data Representation: the little-endian encoding of ROS 2 messages.
  # Numbers are aligned to their size, counted from the end of the four-byte header.
  module CDR
    # Marks little-endian CDR.
    HEADER = "\x00\x01\x00\x00".b.freeze
    PADDING = Array.new(8) { |count| ("\0" * count).b.freeze }.freeze

    # Builds the bytes of a message.
    class Writer
      attr_reader :bytes

      def initialize
        @bytes = HEADER.dup
      end

      def pack(values, directive, size)
        return if values.empty?

        align(size)
        values.pack("#{directive}*", buffer: @bytes)
      end

      def text(value)
        pack([value.bytesize + 1], 'L<', 4)
        @bytes << value.b << "\0"
      end

      # Moves to the next multiple of +size+.
      def align(size)
        padding = -(@bytes.bytesize - HEADER.bytesize) % size
        @bytes << PADDING[padding] if padding.positive?
      end
    end

    # Takes values out of the bytes of a message.
    class Reader
      # Number of the bytes already read.
      attr_reader :position

      def initialize(bytes)
        raise Error, 'only little-endian CDR messages are supported' unless bytes.byteslice(0, 2) == "\x00\x01".b

        @bytes = bytes
        @position = HEADER.bytesize
      end

      def unpack(directive, size, count)
        return [] if count.zero?

        align(size)
        start = advance(size * count)
        @bytes.unpack("#{directive}#{count}", offset: start)
      end

      def text
        length = unpack('L<', 4, 1).first
        start = advance(length)
        @bytes.byteslice(start, [length - 1, 0].max).force_encoding(Encoding::UTF_8)
      end

      # Moves to the next multiple of +size+.
      def align(size)
        @position += -(@position - HEADER.bytesize) % size
      end

      private

      # Returns the position before the move.
      def advance(length)
        start = @position
        @position += length
        raise Error, 'the serialized message is too short' if @position > @bytes.bytesize

        start
      end
    end
  end
end
