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

  def test_sensors_and_transforms
    xml = File.read(CARTPOLE).sub('</mujoco>', '<sensor><jointpos joint="hinge"/></sensor></mujoco>')
    model = Tempfile.create(['model', '.xml']) do |file|
      file.write(xml)
      file.flush
      RbROS2MujocoBridge::Model.load(file.path)
    end
    @simulation = RbROS2MujocoBridge::SimulationNode.new(model, name: unique('sim'), namespace: unique('robot'),
                                                                speed: nil, transforms: true)
    @executor.add_node(@simulation.node)
    sensors = []
    frames = []
    ends = [@node.create_subscription('std_msgs/msg/Float64MultiArray', topic('sensors'), 10) do |one|
      sensors << one.data
    end,
            @node.create_subscription('tf2_msgs/msg/TFMessage', '/tf', 10) { |one| frames.concat(one.transforms) }]
    @simulation.data.qpos[1] = 0.5
    wait_until do
      @simulation.advance
      5.times { @executor.spin_once(RbROS2::Duration.new(0, 1_000_000)) }
      sensors.any? && frames.any?
    end
    assert_in_delta 0.5, sensors.first.first, 0.2
    assert_includes frames.map(&:child_frame_id), 'pole'
    assert_equal 2, ends.size
  end
end
