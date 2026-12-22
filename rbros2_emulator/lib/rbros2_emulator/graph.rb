# frozen_string_literal: true

module RbROS2Emulator
  # Everything that the network does in ROS 2: connects the publishers with the subscriptions and the
  # clients with the services, and wakes up the executors.
  #
  # The objects here are the connections behind the public Node, Publisher, Subscription and so on.
  # As in ROS 2, a connection ends when the program no longer holds the public object.
  module Graph # :nodoc: all
    @monitor = Monitor.new
    @changed = @monitor.new_cond
    @waiting = 0
    @entities = { nodes: [], publishers: [], subscriptions: [], services: [], clients: [] }
    @dropped = Thread::Queue.new

    class << self
      def synchronize(&) = @monitor.synchronize(&)
      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)

      # Lets the executors look for work again.
      def wake
        @changed.broadcast if @waiting.positive?
      end

      # Waits for #wake at most +nanoseconds+. Works only inside #synchronize.
      def wait(nanoseconds = nil)
        @waiting += 1
        @changed.wait(nanoseconds && (nanoseconds / SECOND.to_f))
      ensure
        @waiting -= 1
      end

      def [](kind) = synchronize { remove_dropped || @entities.fetch(kind) }

      # Connects +entity+ for as long as +owner+, the public object, exists.
      def add(kind, entity, owner)
        synchronize do
          self[kind] << entity
          connect(entity.topic) if entity.respond_to?(:topic)
          wake
        end
        ObjectSpace.define_finalizer(owner, dropper(kind, entity))
        entity
      end

      # Removes the connections of a context that shuts down.
      def disconnect(context)
        @entities.each_value { |list| list.reject! { |entity| entity.context.equal?(context) } }
      end

      # Finalizers run at any moment, also while the lists are in use, so they only leave a note.
      def dropper(kind, entity) = proc { @dropped << [kind, entity] }

      def remove_dropped
        until @dropped.empty?
          kind, entity = @dropped.pop
          @entities.fetch(kind).delete_if { |other| other.equal?(entity) }
          entity.node.forget(entity) if entity.respond_to?(:node)
          connect(entity.topic) if entity.respond_to?(:topic)
        end
      end

      def on_topic(kind, topic) = self[kind].select { |entity| entity.topic == topic }
      def service(name) = self[:services].find { |service| service.name == name }

      # Finds the subscriptions of every publisher of +topic+ and hands over the stored messages.
      def connect(topic)
        subscriptions = @entities[:subscriptions].select { |subscription| subscription.topic == topic }
        @entities[:publishers].each do |publisher|
          publisher.connect(subscriptions.select { |one| one.qos.accepts?(publisher.qos) }) if publisher.topic == topic
        end
      end

      def check_type(topic, type_name)
        other = (on_topic(:publishers, topic) + on_topic(:subscriptions, topic)).find do |one|
          one.type_name != type_name
        end
        return unless other

        raise Exceptions::RCLError, "topic #{topic} already exists with the type #{other.type_name}, not #{type_name}"
      end
    end
  end
end
