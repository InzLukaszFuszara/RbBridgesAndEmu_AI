# frozen_string_literal: true

module RbROS2TorchBridge
  # Publishes tensors as <tt>std_msgs/msg/*MultiArray</tt> messages.
  #
  #   publisher = RbROS2TorchBridge::TensorPublisher.new(node, 'actions', dtype: :float64)
  #   publisher.publish(RbTorchAI.ones([2, 3]))
  class TensorPublisher
    # +dtype+ is the type of the elements in the messages; the tensors are converted to it.
    def initialize(node, topic, dtype: :float32, qos: 10)
      @codec = RbBridge::MultiArray.new(dtype)
      @publisher = node.create_generic_publisher(topic, @codec.message_type, qos)
    end

    def publish(tensor) = @publisher.publish(Conversions.pack(@codec, tensor))
    def topic_name = @publisher.topic_name
    def subscription_count = @publisher.subscription_count
  end

  # Calls the block with a tensor for each message of a topic.
  class TensorSubscription
    # +message_dtype+ is the type of the elements in the messages. +dtype+ and +device+ describe the
    # tensors for the block.
    def initialize(node, topic, message_dtype: :float32, dtype: nil, device: nil, qos: 10, &block)
      raise ArgumentError, 'block required' unless block

      codec = RbBridge::MultiArray.new(message_dtype)
      @subscription = node.create_generic_subscription(topic, codec.message_type, qos) do |message|
        block.call(Conversions.unpack(codec, message.to_s, dtype:, device:))
      end
    end

    def topic_name = @subscription.topic_name
    def publisher_count = @subscription.publisher_count
  end
end
