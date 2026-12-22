# frozen_string_literal: true

module RbROS2Emulator
  # Calls the blocks of timers, subscriptions, services and clients of its nodes, one at a time.
  class Executor
    # Options accepted for compatibility: every executor of the emulator works the same way.
    def initialize(_options = nil, *, **)
      @nodes = []
      @found = []
      @canceled = false
      @spinning = false
    end

    def spinning? = @spinning

    # Adds +node+, which may belong to one executor only.
    def add_node(node, _notify = true) # rubocop:disable Style/OptionalBooleanParameter
      link = node.link
      Graph.synchronize do
        raise Error, "Node '#{link.full_name}' has already been added to an executor." if link.executor

        link.executor = self
        @nodes << link
        Graph.wake
      end
      nil
    end

    def remove_node(node, _notify = true) # rubocop:disable Style/OptionalBooleanParameter
      link = node.link
      raise Error, 'Node needs to be associated with this executor.' unless link.executor.equal?(self)

      Graph.synchronize do
        link.executor = nil
        @nodes.delete(link)
        @found.clear
      end
      nil
    end

    # Works until #cancel or the shutdown.
    def spin
      run { nil while execute_next(nil) }
    end

    # Makes one call, waiting for it at most +timeout+ (Duration, +nil+ for no limit).
    def spin_once(timeout = nil)
      run { execute_next(timeout && (Graph.now + timeout.nanoseconds)) }
    end

    # Makes the calls that are ready now, one for each timer, subscription, service and client.
    def spin_some(max_duration = nil)
      deadline = deadline(max_duration)
      run { execute_found(deadline) }
    end

    # Makes calls until none is ready or +max_duration+ passes.
    def spin_all(max_duration)
      raise ArgumentError, 'max_duration must be greater than or equal to 0' if max_duration.nanoseconds.negative?

      deadline = deadline(max_duration)
      run { nil while execute_found(deadline) }
    end

    # Adds +node+ for one #spin_once, #spin_some or #spin_all.
    def spin_node_once(node, timeout = nil) = with_node(node) { spin_once(timeout) }
    def spin_node_some(node) = with_node(node) { spin_some }
    def spin_node_all(node, max_duration) = with_node(node) { spin_all(max_duration) }

    # Works until +future+ is ready: +:success+, +:timeout+ or +:interrupted+.
    def spin_until_future_complete(future, timeout = nil)
      deadline = timeout && !timeout.nanoseconds.negative? ? Graph.now + timeout.nanoseconds : nil
      result = nil
      run do
        until future.ready?
          next if execute_next(deadline)
          next if future.ready?

          break result = stopped? ? :interrupted : :timeout
        end
      end
      result || :success
    end

    # Ends #spin, also from another thread.
    def cancel
      Graph.synchronize do
        @canceled = true
        Graph.wake
      end
      nil
    end

    private

    def with_node(node)
      add_node(node)
      yield
    ensure
      remove_node(node) if node.link.executor.equal?(self)
    end

    def run
      raise Error, 'spin() called while already spinning' if @spinning

      @spinning = true
      @canceled = false
      check_context
      yield
      nil
    ensure
      @spinning = false
    end

    def check_context
      return if @nodes.empty? || @nodes.any? { |node| node.context.valid? }

      raise Exceptions::RCLError, 'the given context is not valid, either init was not called or shutdown was called.'
    end

    def stopped? = @canceled || @nodes.none? { |node| node.context.valid? }

    def deadline(duration)
      duration&.nanoseconds&.positive? ? Graph.now + duration.nanoseconds : nil
    end

    # Makes one call. Returns +false+ when it did not come before +deadline+.
    def execute_next(deadline)
      entity = Graph.synchronize { wait_for_work(deadline) } or return false
      entity.execute
      true
    end

    # Entities found together take turns, so a fast topic does not stop the others.
    def wait_for_work(deadline)
      until stopped?
        while (entity = @found.shift)
          return entity if entity.ready?
        end
        @found = ready_entities
        next unless @found.empty?

        remaining = deadline && (deadline - Graph.now)
        return if remaining && !remaining.positive?

        Graph.wait([remaining, time_to_timer].compact.min)
      end
    end

    def execute_found(deadline)
      @found.clear
      found = Graph.synchronize { ready_entities }
      found.each do |entity|
        return false if stopped? || (deadline && Graph.now > deadline)

        entity.execute if entity.ready?
      end
      found.any?
    end

    # Timers go first, then subscriptions, services and clients, as in rclcpp.
    def ready_entities
      Graph.remove_dropped
      found = []
      @nodes.each { |node| node.find_work(found) }
      found.size > 1 ? found.sort_by.with_index { |entity, index| [entity.priority, index] } : found
    end

    # Nanoseconds to the first timer. Timers in simulated time wait for a change of the clock.
    def time_to_timer
      timers = @nodes.flat_map { |node| node.entities[:timers] }
      return if timers.empty?

      timers.filter_map { |timer| timer.remaining unless timer.canceled? || timer.clock.ros_time_is_active? }.min
    end
  end

  # Executors under the names from +rbros2+.
  module Executors
    class SingleThreadedExecutor < Executor; end
    class StaticSingleThreadedExecutor < Executor; end
    class EventsExecutor < Executor; end

    # Calls the blocks one after another too, in the thread that spins.
    class MultiThreadedExecutor < Executor
      def number_of_threads = 1
    end
  end

  # Group of callbacks (+:mutually_exclusive+ or +:reentrant+). Callbacks never overlap in the emulator.
  class CallbackGroup
    attr_reader :type

    def initialize(type) # :nodoc:
      raise ArgumentError, "unknown callback group type: #{type.inspect}" unless %i[mutually_exclusive
                                                                                    reentrant].include?(type)

      @type = type
    end
  end

  class << self
    # Runs the callbacks of +node+ until the shutdown.
    def spin(node) = with_executor(node, &:spin)

    # Runs the callbacks of +node+ that are ready.
    def spin_some(node) = with_executor(node, &:spin_some)

    def spin_all(node, max_duration)
      with_executor(node) { |executor| executor.spin_all(max_duration) }
    end

    def spin_until_future_complete(node, future, timeout = nil)
      with_executor(node) { |executor| executor.spin_until_future_complete(future, timeout) }
    end

    private

    def with_executor(node)
      executor = Executors::SingleThreadedExecutor.new
      executor.add_node(node)
      yield executor
    ensure
      executor.remove_node(node) if node.link.executor.equal?(executor)
    end
  end
end
