# frozen_string_literal: true

module RbROS2TorchBridge
  # ROS 2 messages as tensors and back.
  module Conversions
    # Element type and number of channels of the encodings of sensor_msgs/msg/Image.
    IMAGE_ENCODINGS = {
      'rgb8' => [:uint8, 3], 'bgr8' => [:uint8, 3], 'rgba8' => [:uint8, 4], 'bgra8' => [:uint8, 4],
      'mono8' => [:uint8, 1], 'mono16' => [:uint16, 1], '16UC1' => [:uint16, 1], '32FC1' => [:float32, 1]
    }.freeze

    module_function

    # Any <tt>std_msgs/msg/*MultiArray</tt> as a tensor with the shape from its layout. +dtype+ and
    # +device+ change the type and the device of the result.
    def to_tensor(message, dtype: nil, device: nil)
      codec = RbBridge::MultiArray.new(RbBridge::MultiArray.type_of(message.class.type_name))
      unpack(codec, message.serialize, dtype:, device:)
    end

    # A tensor as a MultiArray message of the same type.
    def to_message(tensor)
      codec = RbBridge::MultiArray.new(tensor.scalar_type)
      ::RbROS2::Message.load(codec.message_type).deserialize(pack(codec, tensor))
    end

    # Chosen fields of a <tt>sensor_msgs/msg/JointState</tt> one after another. +joints+ sets the order
    # by names: other nodes may send the joints in any order.
    def joint_state_to_tensor(state, joints: state.name, fields: %i[position velocity], dtype: :float32, device: nil)
      places = joints.map do |name|
        state.name.index(name) or raise ArgumentError, "the message has no joint #{name}"
      end
      values = fields.flat_map { |field| state.public_send(field).values_at(*places) }
      raise ArgumentError, "the message has no value of #{fields.join(' or ')} for some joints" if values.include?(nil)

      RbTorchAI.from_bytes(values.pack('d*'), [values.size], :float64, dtype:, device:)
    end

    # <tt>sensor_msgs/msg/Image</tt> as a tensor with the shape channels x height x width.
    def image_to_tensor(image, dtype: nil, device: nil)
      type, channels = IMAGE_ENCODINGS.fetch(image.encoding) do
        raise ArgumentError, "unsupported image encoding: #{image.encoding}"
      end
      size = RbBridge::MultiArray.new(type).element_size
      raise ArgumentError, 'big-endian images are not supported' if size > 1 && image.is_bigendian != 0

      row = image.width * channels * size
      shape = [image.height, image.width, channels]
      tensor = RbTorchAI.from_bytes(image_rows(image, row), shape, type, dtype:, device:)
      tensor.permute([2, 0, 1]).contiguous
    end

    # CDR bytes of a tensor for a generic publisher.
    def pack(codec, tensor)
      tensor = tensor.detach.cpu
      codec.encode(tensor.sizes, tensor.to_bytes(dtype: codec.type), labels: nil)
    end

    # Tensor from CDR bytes of a MultiArray.
    def unpack(codec, bytes, dtype: nil, device: nil)
      content = codec.decode(bytes)
      RbTorchAI.from_bytes(content.data, content.shape, codec.type, dtype:, device:)
    end

    # The rows of an image may end with unused bytes.
    def image_rows(image, row)
      bytes = image.data.pack('C*')
      return bytes if image.step == row

      Array.new(image.height) { |index| bytes.byteslice(index * image.step, row) }.join
    end
    private_class_method :image_rows
  end
end
