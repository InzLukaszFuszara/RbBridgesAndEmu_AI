# frozen_string_literal: true

require_relative 'helper'

class NodeTest < Minitest::Test
  include BackendHelpers

  TRIGGER = 'std_srvs/srv/Trigger'

  def test_names_in_the_graph
    node = new_node
    topic = "/#{unique('topic')}"
    service = "/#{unique('service')}"
    ends = [node.create_publisher(INT, topic, 1), node.create_subscription(INT, topic, 1) { nil },
            node.create_service(TRIGGER, service) { nil }]
    wait_until { node.topic_names_and_types.key?(topic) && node.service_names_and_types.key?(service) }
    assert_equal [[INT], [TRIGGER]], [node.topic_names_and_types[topic], node.service_names_and_types[service]]
    wait_until do
      [node.count_publishers(topic), node.count_subscribers(topic), node.count_services(service)] == [1, 1, 1]
    end
    assert_equal 3, ends.size
  end

  def test_sub_nodes
    node = new_node(namespace: '/robot')
    arm = node.create_sub_node('arm')
    tool = arm.create_sub_node('tool')
    assert_equal ['/robot/arm', 'arm/tool', '/robot'], [arm.effective_namespace, tool.sub_namespace, tool.namespace]
    assert_equal '/robot/arm/tool/state', tool.create_publisher(INT, 'state', 1).topic_name
    assert_equal '/state', tool.create_publisher(INT, '/state', 1).topic_name
  end

  def test_wrong_names
    errors = RbROS2::Exceptions
    assert_raises(errors::InvalidNamespaceError) { RbROS2::Node.new('node', 'wrong space') }
    assert_raises(errors::InvalidServiceNameError) { new_node.create_client(TRIGGER, 'wrong name') }
    assert_equal '/ns/node/x', RbROS2.expand_topic_or_service_name('~/x', 'node', '/ns')
    assert_raises(errors::InvalidServiceNameError) do
      RbROS2.expand_topic_or_service_name('a b', 'node', '/ns', service: true)
    end
  end

  def test_qos_history
    qos = RbROS2::QoS.new(5)
    assert_equal [:keep_last, 5], [qos.history, qos.depth]
    assert_equal :keep_all, qos.keep_all.history
    assert_equal :keep_all, RbROS2::QoS.new(RbROS2::KeepAll.new).history
    assert_equal 7, RbROS2::QoS.new(RbROS2::KeepLast.new(7)).depth
  end

  def test_answers_without_an_executor
    server = RbROS2::Node.new(unique('server'))
    name = unique('service')
    service = server.create_service(TRIGGER, name) { nil }
    client = server.create_client(TRIGGER, name)
    assert client.wait_for_service(SECOND)
    client.async_send_request({})
    request = nil
    wait_until { request = service.take_request }
    service.send_response(request[1], service.service_type::Response.new(success: true))
    answer = nil
    wait_until { answer = client.take_response }
    assert answer[0].success
  end

  def test_forgotten_requests
    client = new_node.create_client(TRIGGER, unique('service'))
    first = client.async_send_request({}).request_id
    2.times { client.async_send_request({}) }
    assert client.remove_pending_request(first)
    refute client.remove_pending_request(first)
    assert_equal 2, client.prune_pending_requests
  end

  def test_waiting_for_a_future_gives_up
    client = new_node.create_client(TRIGGER, unique('service'))
    future = client.async_send_request({})
    assert_equal :timeout, future.wait_for(RbROS2::Duration.new(0, 10_000_000))
  end

  def test_functions_that_spin_one_node
    node = RbROS2::Node.new(unique('node'))
    received = []
    subscription = node.create_subscription(INT, unique('topic'), 10) { |message| received << message.data }
    publisher = node.create_publisher(INT, subscription.topic_name, 10)
    wait_for_connection(publisher)
    [-> { RbROS2.spin_some(node) }, -> { RbROS2.spin_all(node, SECOND) }, -> { @executor.spin_node_once(node, SECOND) },
     -> { @executor.spin_node_all(node, SECOND) }].each_with_index do |spin, index|
      publisher.publish(publisher.message_type.new(data: index))
      let_messages_arrive
      20.times { spin.call if received.size <= index }
      assert_equal index, received.last
    end
  end

  def test_serialized_message
    node = new_node
    received = []
    subscription = node.create_subscription(INT, unique('topic'), 10) { |message| received << message.data }
    publisher = node.create_publisher(INT, subscription.topic_name, 10)
    wait_for_connection(publisher)
    publisher.publish(RbROS2::SerializedMessage.new(publisher.message_type.new(data: 7).serialize))
    wait_until { received.any? }
    assert_equal [7], received
    assert_raises(TypeError) { node.create_generic_publisher(unique('topic'), INT, 1).publish(7) }
  end
end
