# frozen_string_literal: true

module RbROS2TorchBridge
  # Node that answers every observation with an action calculated by a model. It works with a real robot,
  # with RbROS2MujocoBridge::SimulationNode and with any other program that uses the same topics.
  #
  #   policy = RbROS2TorchBridge::PolicyNode.new(model, observation: 'joint_states', action: 'ctrl') do |state|
  #     RbROS2TorchBridge::Conversions.joint_state_to_tensor(state, joints: %w[slider hinge])
  #   end
  #   RbROS2.spin(policy.node)
  class PolicyNode
    # The ROS 2 node, for an executor.
    attr_reader :node

    # +model+ is a module of RbTorchAI::Nn or any object with the method +call+. It receives and returns a
    # batch with one row. The block turns a message of +observation_type+ into a tensor without the
    # dimension of the batch.
    def initialize(model, observation:, action:, observation_type: 'sensor_msgs/msg/JointState', name: 'policy',
                   namespace: '', action_dtype: :float64, qos: 1, &convert)
      @model = model.respond_to?(:forward) ? model.method(:forward) : model.method(:call)
      @convert = convert || Conversions.method(:joint_state_to_tensor)
      @node = ::RbROS2::Node.new(name, namespace)
      @actions = TensorPublisher.new(node, action, dtype: action_dtype)
      @observations = node.create_subscription(observation_type, observation, qos) { |message| act(message) }
    end

    private

    def act(message)
      observation = @convert.call(message).unsqueeze(0)
      action = RbTorchAI::NoGradGuard.new { @model.call(observation) }
      @actions.publish(action.squeeze(0))
    end
  end
end
