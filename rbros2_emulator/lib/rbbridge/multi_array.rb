# frozen_string_literal: true

module RbBridge
  # Arrays of numbers as serialized <tt>std_msgs/msg/*MultiArray</tt> messages.
  #
  # The numbers stay packed in a String all the way from one library to the other, so no Ruby object is
  # created for any of them. ROS 2 programs see ordinary messages.
  #
  #   codec = RbBridge::MultiArray.new(:float32)
  #   bytes = codec.encode([2, 3], [1, 2, 3, 4, 5, 6].pack('e*'))
  #   codec.decode(bytes).shape # => [2, 3]
  class MultiArray
    # Message type, bytes in an element and String#pack code of the element types.
    TYPES = {
      float32: ['std_msgs/msg/Float32MultiArray', 4, 'e'], float64: ['std_msgs/msg/Float64MultiArray', 8, 'E'],
      int8: ['std_msgs/msg/Int8MultiArray', 1, 'c'], int16: ['std_msgs/msg/Int16MultiArray', 2, 's<'],
      int32: ['std_msgs/msg/Int32MultiArray', 4, 'l<'], int64: ['std_msgs/msg/Int64MultiArray', 8, 'q<'],
      uint8: ['std_msgs/msg/UInt8MultiArray', 1, 'C'], uint16: ['std_msgs/msg/UInt16MultiArray', 2, 'S<'],
      uint32: ['std_msgs/msg/UInt32MultiArray', 4, 'L<'], uint64: ['std_msgs/msg/UInt64MultiArray', 8, 'Q<']
    }.freeze

    # A received array. +prefix+ holds the bytes of the elements before the +data_offset+ of the message.
    Content = Struct.new(:shape, :labels, :prefix, :data)

    # Everything in the message before the numbers.
    Head = Struct.new(:bytes, :shape, :labels, :offset, :total)
    private_constant :Head

    # The type of the elements and the ROS name of the message type.
    attr_reader :type, :message_type

    # Bytes in one element.
    attr_reader :element_size

    # The type that carries messages of +message_type+.
    def self.type_of(message_type)
      name, = TYPES.find { |_, (message, *)| message == message_type.to_s }
      name or raise ArgumentError, "#{message_type} is not a MultiArray message"
    end

    def initialize(type)
      @type = type.to_sym
      @message_type, @element_size, @directive = TYPES.fetch(@type) do
        raise ArgumentError, "ROS 2 has no array message for #{type}; use one of: #{TYPES.keys.join(', ')}"
      end
    end

    # CDR bytes of a message with an array of +shape+, whose packed elements are in +data+. +prefix+
    # contains elements that go before the array; +data_offset+ tells the readers to skip them.
    def encode(shape, data, labels: nil, prefix: '')
      count = shape.reduce(1, :*)
      check_size(shape, count * element_size, data)

      head = head_for(shape, labels || default_labels(shape), prefix.bytesize / element_size)
      String.new(capacity: head.bytes.bytesize + prefix.bytesize + data.bytesize) << head.bytes << prefix.b << data.b
    end

    # Reads CDR bytes into a Content.
    def decode(bytes)
      head = @read if @read && bytes.start_with?(@read.bytes)
      head ||= @read = read_head(bytes)
      start = head.bytes.bytesize
      split = head.offset * element_size
      finish = (head.total * element_size) - split
      check_end(bytes, start + split + finish)

      Content.new(head.shape, head.labels, bytes.byteslice(start, split), bytes.byteslice(start + split, finish))
    end

    private

    def check_size(shape, expected, data)
      return if data.bytesize == expected

      raise ArgumentError, "shape #{shape} needs #{expected} bytes, got #{data.bytesize}"
    end

    def check_end(bytes, size)
      raise ArgumentError, 'the message is shorter than its array' if bytes.bytesize < size
    end

    def default_labels(shape) = Array.new(shape.size) { |index| "dim#{index}" }

    # Messages of a loop have the same shape, so the beginning is built once.
    def head_for(shape, labels, offset)
      head = @written
      return head if head && head.shape == shape && head.offset == offset && head.labels == labels

      @written = build_head(shape.dup, labels.dup, offset)
    end

    def build_head(shape, labels, offset)
      size = offset + shape.reduce(1, :*)
      writer = RbROS2Emulator::CDR::Writer.new
      writer.pack([shape.size], 'L<', 4)
      shape.each_with_index do |length, index|
        writer.text(labels.fetch(index))
        writer.pack([length, shape.drop(index).reduce(1, :*)], 'L<', 4)
      end
      writer.pack([offset, size], 'L<', 4)
      writer.align(element_size) if size.positive?
      Head.new(writer.bytes.freeze, shape, labels, offset, size)
    end

    def read_head(bytes)
      reader = RbROS2Emulator::CDR::Reader.new(bytes)
      count = reader.unpack('L<', 4, 1).first
      labels, shape = Array.new(count) { [reader.text, reader.unpack('L<', 4, 2).first] }.transpose
      offset, size = reader.unpack('L<', 4, 2)
      reader.align(element_size) if size.positive?
      raise ArgumentError, "data_offset #{offset} is outside of the #{size} elements" if offset > size

      # Many programs leave the layout empty and send only the data.
      if count.zero?
        shape = [size - offset]
        labels = ['dim0']
      end
      check_shape(shape, size - offset)
      Head.new(bytes.byteslice(0, reader.position), shape, labels, offset, size)
    end

    def check_shape(shape, size)
      return if shape.reduce(1, :*) == size

      raise ArgumentError, "the layout #{shape} does not match the #{size} elements of the message"
    end
  end
end
