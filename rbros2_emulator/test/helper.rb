# frozen_string_literal: true

require 'minitest/autorun'
require 'rbbridge'

# The same tests check the emulator and, with RBROS2_BACKEND=ros2, the real ROS 2.
ENV['RBROS2_BACKEND'] ||= 'emulator'
RbBridge.load_backend

# Helpers that work with both libraries.
module BackendHelpers
  COUNTER = 1.step
  SECOND = RbROS2::Duration.new(1)
  INT = 'std_msgs/msg/Int32'

  def setup
    RbROS2.init unless RbROS2.ok?
    @executor = RbROS2::Executors::SingleThreadedExecutor.new
    @nodes = []
  end

  def teardown
    @nodes.each { |node| @executor.remove_node(node) }
  end

  # Names of nodes and topics never repeat, so a test does not hear the previous ones.
  def unique(name)
    "#{name}_#{Process.pid}_#{COUNTER.next}"
  end

  def new_node(namespace: '', options: nil)
    RbROS2::Node.new(unique('node'), namespace, options:).tap do |node|
      @executor.add_node(node)
      @nodes << node
    end
  end

  # Runs callbacks until the block is true.
  def wait_until(seconds = 5)
    finish = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    until yield
      flunk 'nothing happened in time' if Process.clock_gettime(Process::CLOCK_MONOTONIC) > finish

      @executor.spin_once(RbROS2::Duration.new(0, 10_000_000))
    end
  end

  # ROS 2 needs a moment to connect the ends of a topic.
  def wait_for_connection(publisher, count = 1)
    wait_until { publisher.subscription_count == count }
  end

  # ROS 2 delivers in other threads, the emulator at once.
  def let_messages_arrive
    sleep 0.2 if RbBridge.backend == 'ros2'
  end
end
