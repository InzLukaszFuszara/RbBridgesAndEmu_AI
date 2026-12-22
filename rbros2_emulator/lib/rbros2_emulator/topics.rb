# frozen_string_literal: true

module RbROS2Emulator
  # A published message on its way to the subscriptions: a Message, CDR bytes or both.
  class Envelope # :nodoc:
    attr_reader :info

    def initialize(content, info, shared)
      @message = content if content.is_a?(Message)
      @bytes = content unless @message
      @info = info
      @shared = shared
    end

    # Subscribers may change what they receive, so they never share one message.
    def message(type)
      return type.deserialize(@bytes) unless @message

      @shared ? @message.copy : @message
    end

    def serialized = SerializedMessage.new(@bytes || @message.serialize)
  end

  # Connection of a publisher.
  class PublisherLink # :nodoc:
    attr_reader :node, :topic, :type_name, :qos, :subscriptions

    def initialize(node, topic, type_name, qos)
      @node = node
      @topic = topic
      @type_name = type_name
      @qos = qos
      @subscriptions = @immediate = []
      @stored = []
      @sequence = 0
      @gid = [object_id, 0].pack('Q<2').bytes
    end

    def context = node.context
    def gid = @gid.dup

    # New subscriptions with the transient local durability get the messages published before.
    def connect(subscriptions)
      (subscriptions - @subscriptions).each do |subscription|
        @stored.each { |envelope| subscription.receive(envelope) } if subscription.qos.durability == :transient_local
      end
      @subscriptions = subscriptions
      @immediate = subscriptions.select(&:immediate?)
    end

    def publish(content)
      raise Exceptions::RCLError, "failed to publish: publisher's context is invalid" unless context.valid?

      immediate = Graph.synchronize do
        Graph.remove_dropped
        deliver(envelope(content))
        Graph.wake
        @immediate
      end
      immediate.each(&:execute)
      nil
    end

    private

    def envelope(content)
      now = Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond)
      info = MessageInfo.new(now, now, @sequence += 1, @sequence, @gid)
      Envelope.new(content, info, @subscriptions.size > 1 || store?)
    end

    def store? = qos.durability == :transient_local

    def deliver(envelope)
      subscriptions.each { |subscription| subscription.receive(envelope) unless subscription.ignores?(self) }
      return unless store?

      @stored << envelope
      @stored.shift if qos.limit && @stored.size > qos.limit
    end
  end

  # Connection of a subscription: a queue of messages and the block that receives them.
  class SubscriptionLink # :nodoc:
    attr_reader :node, :topic, :type_name, :qos

    # +convert+ turns an Envelope into the argument of +callback+.
    def initialize(node, topic, type_name, qos, convert:, ignore_local: false, immediate: false, &callback)
      @node = node
      @topic = topic
      @type_name = type_name
      @qos = qos
      @ignore_local = ignore_local
      @immediate = immediate
      @convert = convert
      @callback = callback
      @with_info = callback.arity == 2
      @queue = []
    end

    def context = node.context

    # The clock of the simulation reaches the nodes without an executor.
    def immediate? = @immediate
    def ignores?(publisher) = @ignore_local && publisher.context.equal?(context)
    def ready? = !@queue.empty?
    def priority = 1

    def receive(envelope)
      node.busy(self) unless immediate?
      @queue << envelope
      @queue.shift if qos.limit && @queue.size > qos.limit
    end

    def take(&convert)
      envelope = Graph.synchronize { @queue.shift } or return
      [(convert || @convert).call(envelope), envelope.info]
    end

    def execute
      message, info = take
      return unless info

      @with_info ? @callback.call(message, info) : @callback.call(message)
    end
  end

  # Methods common to the public ends of a topic.
  module TopicEnd
    # Message class, +nil+ for the generic publishers and subscriptions.
    attr_reader :message_type

    def initialize(link, message_type = nil) # :nodoc:
      @link = link
      @message_type = message_type
    end

    # Full name of the topic.
    def topic_name = @link.topic

    # The QoS in use.
    def actual_qos = @link.qos.dup

    # Loans need shared memory of ROS 2.
    def can_loan_messages? = false
  end

  # Publisher created by Node#create_publisher.
  class Publisher
    include TopicEnd

    # Publishes +message+: an instance of #message_type or a SerializedMessage.
    def publish(message)
      case message
      when SerializedMessage then @link.publish(message.to_s)
      when message_type then @link.publish(message.copy)
      else raise TypeError, "expected #{message_type}, got #{message.class}"
      end
    end

    # Number of the connected subscriptions.
    def subscription_count = Graph.synchronize { Graph.remove_dropped || @link.subscriptions.size }
    def intra_process_subscription_count = 0
    def durability_transient_local? = @link.qos.durability == :transient_local

    # Array of bytes that identifies the publisher.
    def gid = @link.gid

    # Messages arrive during #publish, so there is nothing to wait for.
    def wait_for_all_acked(_timeout = nil) = true
    def assert_liveliness = true
  end

  # Subscription created by Node#create_subscription.
  class Subscription
    include TopicEnd

    # Number of the connected publishers.
    def publisher_count
      Graph.on_topic(:publishers, topic_name).count { |publisher| publisher.subscriptions.include?(@link) }
    end

    # Takes a message without an executor: <tt>[message, message_info]</tt> or +nil+.
    def take = @link.take

    # Like #take, with a SerializedMessage.
    def take_serialized = @link.take(&:serialized)

    # Whether the subscription receives CDR bytes.
    def serialized? = false
  end

  # Publisher of serialized messages created by Node#create_generic_publisher.
  class GenericPublisher < Publisher
    # Publishes +message+: a SerializedMessage or a String of CDR bytes.
    def publish(message)
      unless message.is_a?(SerializedMessage) || message.is_a?(String)
        raise TypeError,
              "wrong argument type #{message.class}"
      end

      @link.publish(message.is_a?(String) ? message.b.freeze : message.to_s)
    end
  end

  # Subscription created by Node#create_generic_subscription.
  class GenericSubscription < Subscription
    def serialized? = true
  end

  # Options of a publisher. The callback group has no effect, because callbacks never overlap.
  class PublisherOptions
    attr_accessor :callback_group
  end

  # Options of a subscription.
  class SubscriptionOptions
    attr_accessor :callback_group
    attr_writer :ignore_local_publications

    # Whether to skip the messages published by this process.
    def ignore_local_publications? = @ignore_local_publications || false
  end
end
