# frozen_string_literal: true

require_relative 'helper'

class SimulationNodeTest < Minitest::Test
  include BridgeHelpers

  def start(**)
    @simulation = RbROS2MujocoBridge::SimulationNode.new(CARTPOLE, name: unique('sim'), namespace: unique('robot'),
                                                                   **)
    @executor.add_node(@simulation.node)
    @simulation
  end

  def teardown
    @executor.remove_node(@simulation.node)
    @simulation.close
  end

  def topic(name) = "#{@simulation.node.namespace}/#{name}"

  def test_control_and_state
    start(speed: nil, rate: 50)
    states = []
    clocks = []
    subscriptions = [
      @node.create_subscription('sensor_msgs/msg/JointState', topic('joint_states'), 10) { |state| states << state },
      @node.create_subscription('rosgraph_msgs/msg/Clock', '/clock', 10) { |message| clocks << message.clock.nanosec }
    ]
    control = @node.create_publisher('std_msgs/msg/Float64MultiArray', topic('ctrl'), 10)
    wait_until { control.subscription_count == 1 && subscriptions.all? { |one| one.publisher_count.positive? } }
    control.publish(control.message_type.new(data: [1.0]))
    wait_until { @simulation.data.ctrl[0] == 1.0 }
    wait_until do
      @simulation.advance
      # One spin_once handles one message, and ROS 2 does not promise which one.
      5.times { @executor.spin_once(RbROS2::Duration.new(0, 1_000_000)) }
      states.any? && clocks.any?
    end
    assert_operator states.last.velocity.first, :>, 0
    assert(clocks.all? { |time| (time % 20_000_000).zero? })
  end

  def test_wrong_control_is_ignored
    start(speed: nil)
    control = @node.create_publisher('std_msgs/msg/Float64MultiArray', topic('ctrl'), 10)
    wait_until { control.subscription_count == 1 }
    [[1.0, 2.0], [0.5]].each { |data| control.publish(control.message_type.new(data:)) }
    wait_until { @simulation.data.ctrl[0] == 0.5 }
  end

  def test_timer_and_services
    start(speed: 5.0)
    wait_until { @simulation.data.time > 0.1 }
    call('std_srvs/srv/SetBool', 'pause', { data: true })
    assert_predicate @simulation, :paused?
    call('std_srvs/srv/Trigger', 'reset', {})
    assert_in_delta 0.0, @simulation.data.time
  end

  def call(type, name, request)
    client = @node.create_client(type, "#{@simulation.node.fully_qualified_name}/#{name}")
    assert client.wait_for_service(RbROS2::Duration.new(5))
    future = client.async_send_request(request)
    assert_equal :success, @executor.spin_until_future_complete(future, RbROS2::Duration.new(5))
    assert future.get.success
  end
end
