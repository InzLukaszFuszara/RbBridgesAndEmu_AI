# frozen_string_literal: true

module RbROS2MujocoBridge
  # Node that makes steps of many simulations at the request of a learning program, for example of
  # RbROS2TorchBridge::Environment. RbBridge::Exchange describes the messages.
  #
  #   RbROS2.init
  #   server = RbROS2MujocoBridge::EnvironmentServer.new('cartpole.xml', num_envs: 64, frame_skip: 5)
  #   RbROS2.spin(server.node)
  class EnvironmentServer
    # The ROS 2 node, for an executor.
    attr_reader :node

    # The simulations.
    attr_reader :batch

    # - +model+: path or MuJoCo::MjModel,
    # - +fields+: names of the MjData arrays that the program receives,
    # - +frame_skip+: number of MuJoCo steps in one step of the environment,
    # - +keyframe+ and +noise+: see Batch#reset,
    # - +threads+: number of threads of MuJoCo, all processors by default.
    def initialize(model, name: 'mujoco_env', namespace: '', num_envs: 1, frame_skip: 1, fields: %w[qpos qvel],
                   keyframe: nil, noise: 0.0, threads: nil)
      model = Model.load(model) if model.is_a?(String)
      @batch = Batch.new(model, num_envs, fields:, threads:)
      @frame_skip = frame_skip
      @start = { keyframe:, noise: }
      @random = Random.new
      @codec = RbBridge::MultiArray.new(:float64)
      @node = ::RbROS2::Node.new(name, namespace)
      connect
    end

    # Description of the simulations sent to the clients.
    def spec
      low, high = Model.control_limits(batch.model)
      { num_envs: batch.size, columns: batch.columns, actions: Model.actuators(batch.model), action_low: low || [],
        action_high: high || [], time_step: batch.model.opt.timestep * @frame_skip }
    end

    # Frees the memory of MuJoCo. Call it after the executor has stopped.
    def close = batch.close

    private

    def connect
      topics = RbBridge::Exchange.topics('~')
      type = RbBridge::Exchange::ARRAY_TYPE
      @state = node.create_generic_publisher(topics[:state], type, 10)
      @commands = node.create_generic_subscription(topics[:command], type, 10) { |message| receive(message.to_s) }
      @spec = node.create_publisher(RbBridge::Exchange::SPEC_TYPE, topics[:spec], RbBridge::Exchange.spec_qos)
      @spec.publish(@spec.message_type.new(data: RbBridge::Exchange.dump_spec(spec)))
    end

    # A repeated command means that the answer has been lost.
    def receive(bytes)
      command = RbBridge::Exchange.load_command(@codec, bytes)
      @answer = answer(command) unless command.sequence == @sequence
      @sequence = command.sequence
      @state.publish(@answer)
    end

    def answer(command)
      command.operation == RbBridge::Exchange::RESET ? reset(command) : batch.step(command.data, @frame_skip)
      state = RbBridge::Exchange::State.new(command.sequence, [batch.size, batch.width], batch.state)
      RbBridge::Exchange.dump_state(@codec, state)
    end

    def reset(command)
      @random = Random.new(command.seed) if command.seed
      chosen = command.data.unpack('E*')
      batch.reset(chosen.each_index.reject { |index| chosen[index].zero? }, **@start, random: @random)
    end
  end
end
