# frozen_string_literal: true

require_relative 'helper'

class MultiArrayTest < Minitest::Test
  FORMATS = { float32: 'e*', float64: 'E*', int8: 'c*', int16: 's<*', int32: 'l<*', int64: 'q<*', uint8: 'C*',
              uint16: 'S<*', uint32: 'L<*', uint64: 'Q<*' }.freeze

  def test_every_type_is_an_ordinary_message
    FORMATS.each do |type, format|
      codec = RbBridge::MultiArray.new(type)
      data = [1, 2, 3, 4, 5, 6].pack(format)
      bytes = codec.encode([2, 3], data, labels: %w[row column])
      message = RbROS2::Message.load(codec.message_type).deserialize(bytes)
      assert_equal [1, 2, 3, 4, 5, 6], message.data, type
      assert_equal([['row', 2, 6], ['column', 3, 3]], message.layout.dim.map do |dim|
        [dim.label, dim.size, dim.stride]
      end)
      content = codec.decode(message.serialize)
      assert_equal [[2, 3], %w[row column], '', data], content.to_a, type
    end
  end

  def test_prefix_is_outside_of_the_array
    codec = RbBridge::MultiArray.new(:float64)
    2.times do |round|
      bytes = codec.encode([1], [round].pack('E'), prefix: [7, 8].pack('E2'))
      assert_equal 2, RbROS2::Message.load(codec.message_type).deserialize(bytes).layout.data_offset
      content = codec.decode(bytes)
      assert_equal [[7.0, 8.0], [round.to_f]], [content.prefix.unpack('E*'), content.data.unpack('E*')]
    end
  end

  def test_message_without_a_layout
    message = RbROS2::Message.load('std_msgs/msg/Float32MultiArray').new(data: [1.0, 2.0])
    assert_equal [2], RbBridge::MultiArray.new(:float32).decode(message.serialize).shape
  end

  def test_empty_array
    codec = RbBridge::MultiArray.new(:float64)
    assert_equal [[0, 3], ''], codec.decode(codec.encode([0, 3], '')).to_h.values_at(:shape, :data)
  end

  def test_errors
    codec = RbBridge::MultiArray.new(:float64)
    assert_raises(ArgumentError) { codec.encode([2], [1].pack('E')) }
    assert_raises(ArgumentError) { codec.decode(codec.encode([2], [1, 2].pack('E*')).byteslice(0..-9)) }
    type = RbROS2::Message.load(codec.message_type)
    wrong = type.new(layout: { dim: [{ label: 'a', size: 3, stride: 3 }], data_offset: 0 }, data: [1.0])
    assert_raises(ArgumentError) { codec.decode(wrong.serialize) }
    assert_raises(ArgumentError) { RbBridge::MultiArray.new(:float16) }
  end

  def test_other_version_of_the_exchange
    text = JSON.generate(protocol: RbBridge::Exchange::PROTOCOL + 1)
    assert_match(/update the gems/, assert_raises(ArgumentError) { RbBridge::Exchange.load_spec(text) }.message)
  end
end
