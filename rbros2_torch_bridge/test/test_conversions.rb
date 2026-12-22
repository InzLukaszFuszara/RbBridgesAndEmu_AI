# frozen_string_literal: true

require_relative 'helper'

class TorchConversionsTest < Minitest::Test
  include TensorHelpers

  C = RbROS2TorchBridge::Conversions

  def test_tensors_of_every_type
    %i[float32 float64 int8 int16 int32 int64 uint8].each do |type|
      message = C.to_message(tensor([[1, 2, 3], [4, 5, 6]], type))
      assert_equal [[2, 3], [1, 2, 3, 4, 5, 6]], [message.layout.dim.map(&:size), message.data], type
      result = C.to_tensor(message)
      assert_equal [type, [2, 3], [1, 2, 3, 4, 5, 6]], [result.scalar_type, result.sizes, values(result)]
    end
  end

  def test_view_with_a_gradient
    source = tensor([[1.0, 2.0], [3.0, 4.0]]).requires_grad_(true)
    assert_equal [1.0, 3.0, 2.0, 4.0], C.to_message(source.transpose(0, 1)).data
  end

  def test_change_of_the_type
    message = RbROS2::Message.load('std_msgs/msg/Float64MultiArray').new(data: [0.5])
    assert_equal :float32, C.to_tensor(message, dtype: :float32).scalar_type
    assert_raises(ArgumentError) { C.to_tensor(RbROS2::Message.load('std_msgs/msg/String').new) }
  end

  def test_joint_state_in_the_chosen_order
    state = RbROS2::Message.load('sensor_msgs/msg/JointState').new(name: %w[a b], position: [1.0, 2.0],
                                                                   velocity: [3.0, 4.0])
    assert_equal [2.0, 1.0, 4.0, 3.0], values(C.joint_state_to_tensor(state, joints: %w[b a]))
    assert_equal [1.0], values(C.joint_state_to_tensor(state, joints: ['a'], fields: [:position]))
    assert_raises(ArgumentError) { C.joint_state_to_tensor(state, joints: ['c']) }
    assert_raises(ArgumentError) { C.joint_state_to_tensor(state, fields: [:effort]) }
  end

  def test_image_with_padded_rows
    image = RbROS2::Message.load('sensor_msgs/msg/Image').new(height: 2, width: 1, encoding: 'rgb8', step: 4,
                                                              data: [1, 2, 3, 0, 4, 5, 6, 0])
    result = C.image_to_tensor(image, dtype: :float32)
    assert_equal [[3, 2, 1], [1, 4, 2, 5, 3, 6]], [result.sizes, values(result)]
    image.encoding = 'yuv422'
    assert_raises(ArgumentError) { C.image_to_tensor(image) }
  end
end

class TensorTopicsTest < Minitest::Test
  include BridgeHelpers
  include TensorHelpers

  def test_tensor_on_a_topic
    received = []
    subscription = RbROS2TorchBridge::TensorSubscription.new(@node, unique('t'), dtype: :float64) { |one| received << one }
    publisher = RbROS2TorchBridge::TensorPublisher.new(@node, unique('t'))
    wait_until { publisher.subscription_count == 1 && subscription.publisher_count == 1 }
    publisher.publish(tensor([[1, 2]], :int64))
    wait_until { received.any? }
    assert_equal [:float64, [1, 2], [1.0, 2.0]], [received[0].scalar_type, received[0].sizes, values(received[0])]
  end

  def test_policy_controls_the_simulation
    simulation = RbROS2MujocoBridge::SimulationNode.new(CARTPOLE, name: unique('sim'), namespace: unique('n'),
                                                                  speed: nil)
    model = RbTorchAI::Nn::LinearImpl.new(4, 1)
    RbTorchAI::NoGradGuard.new do
      model.parameters[0].zero_
      model.parameters[1].fill_(0.25)
    end
    space = simulation.node.namespace
    policy = RbROS2TorchBridge::PolicyNode.new(model, observation: "#{space}/joint_states", action: "#{space}/ctrl",
                                                      name: unique('policy'))
    nodes = [simulation.node, policy.node]
    nodes.each { |node| @executor.add_node(node) }
    wait_until do
      simulation.publish
      simulation.data.ctrl[0] == 0.25
    end
    nodes.each { |node| @executor.remove_node(node) }
    simulation.close
  end
end
