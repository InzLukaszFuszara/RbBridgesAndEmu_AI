# frozen_string_literal: true

require_relative 'helper'

# Behaviour that programs may expect from both rbros2 and the emulator.
class ContractTest < Minitest::Test
  include BackendHelpers

  def numbers(*values, publisher:) = values.each { |value| publisher.publish(publisher.message_type.new(data: value)) }

  def connected_pair(qos = 10)
    node = new_node
    topic = unique('topic')
    received = []
    subscription = node.create_subscription(INT, topic, qos) { |message| received << message.data }
    publisher = node.create_publisher(INT, topic, qos)
    wait_for_connection(publisher)
    [publisher, received, subscription]
  end

  def test_messages_arrive_in_order_only_during_spinning
    publisher, received, = connected_pair
    numbers(1, 2, 3, publisher:)
    let_messages_arrive
    assert_empty received
    wait_until { received.size == 3 }
    assert_equal [1, 2, 3], received
  end

  def test_queue_keeps_the_newest_messages
    publisher, received, = connected_pair(2)
    numbers(1, 2, 3, 4, publisher:)
    let_messages_arrive
    @executor.spin_all(SECOND)
    assert_equal [3, 4], received
  end

  def test_spin_some_takes_at_most_one_message_from_a_subscription
    publisher, received, = connected_pair
    numbers(1, 2, publisher:)
    let_messages_arrive
    @executor.spin_some
    assert_operator received.size, :<=, 1
  end

  def test_take_without_an_executor
    publisher, _received, subscription = connected_pair
    numbers(7, publisher:)
    let_messages_arrive
    message, info = subscription.take
    assert_equal [7, 1], [message.data, info.publication_sequence_number]
    assert_nil subscription.take
  end

  def test_subscriber_gets_its_own_message
    node = new_node
    topic = unique('topic')
    received = []
    2.times.map do
      node.create_subscription('std_msgs/msg/Float64MultiArray', topic, 10) do |message|
        message.data << 9.0
        received << message.data
      end
    end => subscriptions
    publisher = node.create_publisher('std_msgs/msg/Float64MultiArray', topic, 10)
    wait_for_connection(publisher, 2)
    message = publisher.message_type.new(data: [1.0])
    publisher.publish(message)
    message.data[0] = 5.0
    wait_until { received.size == 2 }
    assert_equal [[1.0, 9.0], [1.0, 9.0]], received
    assert_equal 2, subscriptions.size
  end

  def test_late_subscriber_gets_the_stored_message
    node = new_node
    topic = unique('topic')
    qos = RbROS2::QoS.new(1).transient_local
    publisher = node.create_publisher(INT, topic, qos)
    numbers(1, 2, publisher:)
    received = []
    ignored = []
    late = node.create_subscription(INT, topic, qos) { |message| received << message.data }
    volatile = node.create_subscription(INT, topic, 1) { |message| ignored << message.data }
    wait_until { received.any? }
    assert_equal [[2], []], [received, ignored]
    assert_equal late.topic_name, volatile.topic_name
  end

  def test_incompatible_qos_does_not_connect
    node = new_node
    topic = unique('topic')
    publisher = node.create_publisher(INT, topic, RbROS2::QoS.new(1).best_effort)
    subscription = node.create_subscription(INT, topic, 1) { flunk }
    let_messages_arrive
    assert_equal [0, 0], [publisher.subscription_count, subscription.publisher_count]
  end

  def test_generic_and_typed_ends_understand_each_other
    node = new_node
    topic = unique('topic')
    typed = []
    bytes = []
    type = RbROS2::Message.load('sensor_msgs/msg/JointState')
    subscriptions = [node.create_subscription(type, topic, 10) { |message| typed << message },
                     node.create_generic_subscription(topic, type.type_name, 10) { |message| bytes << message.to_s }]
    publishers = [node.create_publisher(type, topic, 10), node.create_generic_publisher(topic, type.type_name, 10)]
    publishers.each { |publisher| wait_for_connection(publisher, subscriptions.size) }
    message = type.new(name: ['a'], position: [1.5])
    publishers[0].publish(message)
    publishers[1].publish(message.serialize)
    wait_until { typed.size == 2 && bytes.size == 2 }
    assert_equal [message] * 4, typed + bytes.map { |one| type.deserialize(one) }
  end

  def test_values_are_converted_like_in_cpp
    type = RbROS2::Message.load('std_msgs/msg/Float32MultiArray')
    assert_equal [1.0, 0.10000000149011612], type.deserialize(type.new(data: [1, 0.1]).serialize).data
    assert_raises(TypeError) { type.new(data: ['1']).serialize }
    bytes = RbROS2::Message.load('std_msgs/msg/UInt8MultiArray')
    assert_raises(RangeError) { bytes.new(data: [256]).serialize }
    assert_raises(RangeError) { bytes.new(data: [-1]).serialize }
    assert_raises(ArgumentError) do
      RbROS2::Message.load('sensor_msgs/msg/Imu').new(orientation_covariance: [1.0]).serialize
    end
    assert_raises(ArgumentError) { type.new(unknown: 1) }
  end

  def test_publishing_another_type
    publisher, = connected_pair
    assert_raises(TypeError) { publisher.publish('text') }
    assert_raises(RbROS2::Exceptions::RCLError) { new_node.create_publisher('std_msgs/msg/String', publisher.topic_name, 1) }
  end

  def test_names
    node = new_node(namespace: 'robot')
    assert_equal ['/robot', "/robot/#{node.name}"], [node.namespace, node.fully_qualified_name]
    names = %w[a /a ~/a].map { |name| node.create_publisher(INT, name, 1).topic_name }
    assert_equal ['/robot/a', '/a', "/robot/#{node.name}/a"], names
    assert_raises(RbROS2::Exceptions::InvalidTopicNameError) { node.create_publisher(INT, 'a b', 1) }
    assert_raises(RbROS2::Exceptions::InvalidNodeNameError) { RbROS2::Node.new('a b') }
  end

  def test_service
    node = new_node
    name = unique('service')
    service = node.create_service('std_srvs/srv/SetBool', name) do |request, response|
      response.success = request.data
      response.message = 'done'
    end
    client = node.create_client('std_srvs/srv/SetBool', name)
    assert client.wait_for_service(SECOND)
    future = client.async_send_request({ data: true })
    assert_equal :success, @executor.spin_until_future_complete(future, SECOND)
    assert_equal [true, 'done'], [future.get.success, future.get.message]
    assert_equal service.service_name, client.service_name
  end

  def test_deferred_response
    node = new_node
    name = unique('service')
    waiting = nil
    service = node.create_service('std_srvs/srv/Trigger', name, defer_response: true) { |id, _request| waiting = id }
    client = node.create_client('std_srvs/srv/Trigger', name)
    client.wait_for_service(SECOND)
    answers = []
    future = client.async_send_request({}) { |result| answers << result.get.message }
    wait_until { waiting }
    assert_equal :timeout, future.wait_for(RbROS2::Duration.new(0))
    service.send_response(waiting, { success: true, message: 'later' })
    wait_until { answers.any? }
    assert_equal ['later'], answers
  end

  def test_missing_service
    client = new_node.create_client('std_srvs/srv/Trigger', unique('service'))
    refute client.wait_for_service(RbROS2::Duration.new(0, 1_000_000))
    result = @executor.spin_until_future_complete(client.async_send_request({}), RbROS2::Duration.new(0, 1_000_000))
    assert_equal :timeout, result
  end

  def test_timer
    node = new_node
    calls = 0
    timer = node.create_wall_timer(RbROS2::Duration.new(0, 5_000_000)) { calls += 1 }
    sleep 0.03
    2.times { @executor.spin_some }
    assert_includes 1..2, calls, 'missed calls are skipped'
    timer.cancel
    sleep 0.01
    calls = 0
    @executor.spin_some
    assert_equal [0, true], [calls, timer.canceled?]
    timer.reset
    wait_until { calls.positive? }
  end

  def test_simulated_time
    options = RbROS2::NodeOptions.new
    options.append_parameter_override('use_sim_time', true)
    simulated = new_node(options:)
    calls = 0
    timer = simulated.create_timer(SECOND) { calls += 1 }
    clock = new_node.create_publisher('rosgraph_msgs/msg/Clock', '/clock', 10)
    wait_until { clock.subscription_count.positive? }
    [1, 2, 5].each do |second|
      clock.publish(clock.message_type.new(clock: { sec: second, nanosec: 0 }))
      wait_until { simulated.now.nanoseconds == second * 1_000_000_000 }
      @executor.spin_some
    end
    wait_until { calls == 3 }
    refute_predicate timer, :steady?
  end

  def test_parameters
    node = new_node
    assert_equal 3, node.declare_parameter('count', 3)
    assert node.set_parameter(RbROS2::Parameter.new('count', 4)).successful
    result = node.set_parameter(RbROS2::Parameter.new('count', 'four'))
    assert_equal [false, 4], [result.successful, node.get_parameter('count').value]
    assert_match(/Wrong parameter type/, result.reason)
    assert_raises(RbROS2::Exceptions::ParameterNotDeclaredException) { node.get_parameter('unknown') }
    assert_raises(RbROS2::Exceptions::ParameterAlreadyDeclaredException) { node.declare_parameter('count', 1) }
  end

  def test_parameter_rules
    node = new_node
    descriptor = RbROS2::Message.load('rcl_interfaces/msg/ParameterDescriptor')
    limits = [{ from_value: 0.0, to_value: 2.0, step: 0.0 }]
    node.declare_parameter('fixed', 1, descriptor: descriptor.new(read_only: true))
    node.declare_parameter('limited', 1.0, descriptor: descriptor.new(floating_point_range: limits))
    handle = node.add_on_set_parameters_callback do |parameters|
      { successful: parameters.first.value != 0.5, reason: 'half' }
    end
    results = [['fixed', 2], ['limited', 3.0], ['limited', 0.5], ['limited', 1.5]].map do |name, value|
      node.set_parameter(RbROS2::Parameter.new(name, value)).successful
    end
    assert_equal [false, false, false, true], results
    node.remove_on_set_parameters_callback(handle)
    assert node.set_parameter(RbROS2::Parameter.new('limited', 0.5)).successful
  end

  def test_error_in_a_callback_stops_spinning
    publisher, = connected_pair
    subscription = @nodes.first.create_subscription(INT, publisher.topic_name, 10) { raise 'broken' }
    wait_for_connection(publisher, 2)
    numbers(1, publisher:)
    error = assert_raises(RuntimeError) { wait_until { false } }
    assert_equal ['broken', publisher.topic_name], [error.message, subscription.topic_name]
  end

  def test_node_belongs_to_one_executor
    assert_raises(RbROS2::Error) { RbROS2.spin_some(new_node) }
  end

  def test_cancel_from_another_thread
    new_node
    thread = Thread.new do
      sleep 0.05
      @executor.cancel
    end
    assert_nil @executor.spin
    thread.join
  end

  def test_time
    duration = RbROS2::Duration.new(1, 5)
    time = RbROS2::Time.new(5, 3)
    assert_equal [6_000_000_008, 2_500_000_012], [(time + duration).nanoseconds, (duration * 2.5).nanoseconds]
    assert_instance_of RbROS2::Duration, time - time
    assert_equal [-1, 0], [RbROS2::Duration.new(-1).to_msg.sec, RbROS2::Duration.new(-1).to_msg.nanosec]
    assert_raises(RbROS2::Error) { time < RbROS2::Time.new(5, 3, :ros_time) }
    assert_raises(RbROS2::Error) { RbROS2::Time.new(-1) }
  end

  # Objects that the program drops stop working, so programs have to keep them in both libraries.
  def test_dropped_subscription
    node = new_node
    topic = unique('topic')
    publisher = node.create_publisher(INT, topic, 10)
    Thread.new { 20.times { node.create_subscription(INT, topic, 10) { nil } } }.join
    50.times do
      GC.start
      sleep 0.01
      break if publisher.subscription_count < 20
    end
    assert_operator publisher.subscription_count, :<, 20
  end

  def test_names_are_strings
    node = new_node
    [
      -> { RbROS2::Node.new(:name) }, -> { RbROS2::Node.new('name', :space) }, -> { RbROS2::Parameter.new(:name, 1) },
      -> { node.declare_parameter(:name, 1) }, -> { node.get_parameter(:name) },
      -> { node.create_publisher(INT, :name, 1) }, -> { node.create_client('std_srvs/srv/Trigger', :name) }
    ].each { |call| assert_raises(TypeError, &call) }
  end
end
