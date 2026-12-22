# frozen_string_literal: true

module RbROS2TorchBridge
  # Raised when the simulation does not answer.
  class TimeoutError < StandardError; end

  # Simulations for reinforcement learning, controlled through ROS 2 or its emulator. The other side is
  # RbROS2MujocoBridge::EnvironmentServer or another node that follows RbBridge::Exchange.
  #
  # The methods follow the vector environments of Gymnasium. All tensors have the simulations in the
  # first dimension. A task is a subclass that says what the program sees and what it is rewarded for:
  #
  #   class CartPole < RbROS2TorchBridge::Environment
  #     def reward(_state, _action) = RbTorchAI.ones([num_envs])
  #     def terminated(state) = state['qpos'].select(1, 1).abs > 0.2
  #   end
  #
  #   env = CartPole.new(executor:, max_episode_steps: 500)
  #   observation, = env.reset(seed: 1)
  #   observation, reward, terminated, truncated, info = env.step(env.action_space.sample(env.num_envs))
  #
  # A simulation that ends its episode starts again within the same step. +observation+ then belongs to
  # the new episode, and <tt>info[:final_observation]</tt> has the last one of the old episode.
  class Environment
    # Time between two attempts to send the same command.
    RETRY = 1.0

    # Named columns of the table with the state of all simulations.
    class State
      # The whole table: +num_envs+ rows.
      attr_reader :table

      def initialize(table, columns) # :nodoc:
        @table = table
        @columns = columns
      end

      # Columns of a MjData array, for example <tt>state['qpos']</tt>.
      def [](field)
        start, count = @columns.fetch(field.to_s) do
          raise KeyError, "the server sends #{@columns.keys.join(', ')}, not #{field}: add it to fields:"
        end
        table.narrow(1, start, count)
      end
    end

    # Description sent by the server.
    attr_reader :spec

    # Number of simulations.
    attr_reader :num_envs

    # Box with the limits of the actions.
    attr_reader :action_space

    # Node of the environment.
    attr_reader :node

    # - +executor+: executor that also runs the server in the same process; without it the server has to
    #   work in another process or thread,
    # - +server+: name of the server node, with its namespace,
    # - +max_episode_steps+: length of an episode after which it is truncated,
    # - +dtype+, +device+: type and device of the tensors,
    # - +timeout+: seconds without an answer that raise TimeoutError.
    def initialize(executor: nil, server: '/mujoco_env', name: 'environment', max_episode_steps: nil,
                   dtype: :float32, device: nil, timeout: 10.0)
      @tensor_options = { dtype:, device: }
      @max_episode_steps = max_episode_steps
      @timeout = timeout
      @codec = RbBridge::MultiArray.new(:float64)
      # A new client must not repeat the numbers of the previous one.
      @sequence = Random.rand(2**48)
      @node = ::RbROS2::Node.new(name)
      @executor = executor || ::RbROS2::Executors::SingleThreadedExecutor.new
      @executor.add_node(node)
      connect(RbBridge::Exchange.topics(server))
      read_spec
    end

    # Starts all simulations again. The same +seed+ gives the same episodes. Returns the observation and
    # a Hash with the State.
    def reset(seed: nil)
      @episodes = EpisodeCounter.new(num_envs, @max_episode_steps)
      @state = restart(RbTorchAI.ones([num_envs]), seed)
      [observation(@state), { state: @state }]
    end

    # Makes one step with +action+ (+num_envs+ x actions). Returns the observation, the reward, the
    # flags of terminated and truncated episodes, and a Hash with additional information.
    def step(action)
      raise 'call reset before the first step' unless @state

      state = request(RbBridge::Exchange::STEP, action)
      reward = reward(state, action)
      terminated = terminated(state)
      truncated = flags(@episodes.step)
      @state, info = continue(state, terminated, truncated)
      [observation(@state), reward, terminated, truncated, info]
    end

    # Box of the observations.
    def observation_space
      raise 'call reset before reading the observation space' unless @state

      @observation_space ||= Box.unbounded(observation(@state).sizes.drop(1))
    end

    # Seconds of the simulation in one step.
    def time_step = spec.fetch(:time_step)

    # Disconnects the environment from the executor.
    def close
      @executor.remove_node(node)
      nil
    end

    # What the program sees; by default all columns of +state+. Tasks may replace it.
    def observation(state) = state.table

    # Reward for +action+ that led to +state+: a tensor with +num_envs+ numbers.
    def reward(_state, _action) = raise(NotImplementedError, "#{self.class} has to define reward")

    # Which episodes ended in +state+: a tensor with +num_envs+ logical values; by default none.
    def terminated(state) = RbTorchAI.zeros_like(state.table.select(1, 0), dtype: :bool)

    private

    def connect(topics)
      type = RbBridge::Exchange::ARRAY_TYPE
      @commands = node.create_generic_publisher(topics[:command], type, 10)
      @states = node.create_generic_subscription(topics[:state], type, 10) { |message| receive(message.to_s) }
      @specs = node.create_subscription(RbBridge::Exchange::SPEC_TYPE, topics[:spec],
                                        RbBridge::Exchange.spec_qos) do |message|
        @spec = RbBridge::Exchange.load_spec(message.data)
      end
    end

    def read_spec
      wait("no description on #{@specs.topic_name}: is the simulation running?") { spec }
      @num_envs = spec.fetch(:num_envs)
      @action_space = Box.from_limits(spec.fetch(:action_low), spec.fetch(:action_high))
      start = 0
      @columns = spec.fetch(:columns).to_h do |name, count|
        [name.to_s, [start, count]].tap { start += count }
      end
    end

    # Episodes that ended start again; the others keep their state.
    def continue(state, terminated, truncated)
      ended = [terminated, truncated].map { |flags| flags.cpu.to_bytes }
      return [state, { state: }] unless ended.any? { |flags| flags.include?("\1") }

      done = terminated.logical_or(truncated)
      final = { final_observation: observation(state), final_state: state, done: }
      @episodes.restart(done.cpu.to_bytes)
      state = restart(done, nil)
      [state, { state:, **final }]
    end

    # Packed logical values as a tensor.
    def flags(bytes) = RbTorchAI.from_bytes(bytes, [num_envs], :bool, device: @tensor_options[:device])

    def restart(chosen, seed) = request(RbBridge::Exchange::RESET, chosen.reshape([num_envs, 1]), seed)

    # Sends a command and waits for the State that answers it.
    def request(operation, tensor, seed = nil)
      tensor = tensor.detach.cpu
      check_shape(tensor, operation)
      command = RbBridge::Exchange::Command.new(@sequence += 1, operation, seed, tensor.sizes,
                                                tensor.to_bytes(dtype: :float64))
      bytes = RbBridge::Exchange.dump_command(@codec, command)
      @answer = nil
      wait('the simulation does not answer', -> { @commands.publish(bytes) }) { @answer }
      table = RbTorchAI.from_bytes(@answer.data, @answer.shape, :float64, **@tensor_options)
      State.new(table, @columns)
    end

    def check_shape(tensor, operation)
      expected = [num_envs, operation == RbBridge::Exchange::STEP ? action_space.shape.first : 1]
      return if tensor.sizes == expected

      raise ArgumentError, "the action needs the shape #{expected}, not #{tensor.sizes}"
    end

    # Answers to earlier commands may still come after a repetition.
    def receive(bytes)
      state = RbBridge::Exchange.load_state(@codec, bytes)
      @answer = state if state.sequence == @sequence
    end

    # Runs the executor until the block returns a value. +attempt+ is repeated every RETRY seconds.
    def wait(problem, attempt = nil)
      finish = now + @timeout
      until yield
        raise TimeoutError, "#{problem} (#{@timeout} s)" if now > finish

        attempt&.call
        pause = now + RETRY
        @executor.spin_once(::RbROS2::Duration.from_seconds([pause - now, 0].max)) until yield || now > pause
      end
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
