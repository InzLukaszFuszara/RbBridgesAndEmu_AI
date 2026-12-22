# frozen_string_literal: true

require_relative 'helper'
require 'rbconfig'

class EnvironmentTest < Minitest::Test
  include BridgeHelpers
  include TensorHelpers

  # Task used in the tests.
  class Task < RbROS2TorchBridge::Environment
    def reward(state, action) = state['qpos'].select(1, 0) + action.select(1, 0)
    def terminated(state) = state['qpos'].select(1, 1).abs > 0.3
  end

  def setup
    super
    @server_name = unique('env')
    @open = []
  end

  def teardown
    @open.reverse_each(&:close)
    @executor.remove_node(@server.node) if @server
    @server&.close
  end

  def environment(num_envs: 2, noise: 0.0, **options)
    @server ||= RbROS2MujocoBridge::EnvironmentServer.new(CARTPOLE, name: @server_name, num_envs:,
                                                                    noise:).tap do |server|
      @executor.add_node(server.node)
    end
    Task.new(executor: @executor, server: "/#{@server_name}", name: unique('client'), **options).tap do |env|
      @open << env
    end
  end

  def test_spaces
    env = environment
    env.reset
    assert_equal [[4], [1], [-1.0], [1.0]],
                 [env.observation_space.shape, env.action_space.shape, values(env.action_space.low),
                  values(env.action_space.high)]
    sample = env.action_space.sample(100)
    assert_equal [100, 1], sample.sizes
    assert values(sample).all?(-1.0..1.0)
    assert_equal [1.0], values(env.action_space.clip(tensor([5.0])))
  end

  def test_step
    env = environment
    observation, = env.reset
    assert_equal [[2, 4], [0.0] * 8], [observation.sizes, values(observation)]
    observation, reward, terminated, truncated, info = env.step(tensor([[1.0], [0.0]]))
    assert_equal [:float32, [2], [2], [2]], [observation.scalar_type, reward.sizes, terminated.sizes, truncated.sizes]
    refute info.key?(:final_observation)
    assert_operator values(observation)[0], :>, 0
    assert_equal [0.0] * 4, values(observation).last(4)
  end

  def test_limit_of_steps_starts_new_episodes
    env = environment(max_episode_steps: 3)
    env.reset
    results = Array.new(4) { env.step(tensor([[1.0], [0.5]])) }
    assert_equal([[0, 0], [0, 0], [1, 1], [0, 0]], results.map { |result| values(result[3]).map(&:to_i) })
    observation, *, info = results[2]
    assert_equal [0.0] * 8, values(observation)
    assert_operator values(info[:final_observation])[0], :>, 0
    assert_equal values(results[0][0]), values(results[3][0]), 'both episodes start in the same state'
  end

  def test_only_the_ended_episode_starts_again
    env = environment(max_episode_steps: 200)
    env.reset
    *, terminated, truncated, info = env.step(tensor([[1.0], [0.0]])) until info&.key?(:final_observation)
    assert_equal([[1.0, 0.0], [0.0, 0.0], [1.0, 0.0]], [terminated, truncated, info[:done]].map { |one| values(one) })
  end

  def test_seed
    first, second, third = [3, 3, 4].map { |seed| values(environment(noise: 0.05).reset(seed:)[0]) }
    assert_equal first, second
    refute_equal first, third
  end

  def test_errors
    env = environment
    assert_raises(RuntimeError) { env.step(tensor([[1.0], [1.0]])) }
    env.reset
    assert_raises(ArgumentError) { env.step(tensor([1.0, 1.0])) }
    assert_match(/add it to fields/, assert_raises(KeyError) { env.reset[1][:state]['xpos'] }.message)
  end

  def test_missing_server
    error = assert_raises(RbROS2TorchBridge::TimeoutError) do
      Task.new(server: '/nobody', name: unique('client'), timeout: 0.2)
    end
    assert_match(/is the simulation running/, error.message)
  end

  # Commands or answers that the network loses.
  def test_lost_messages
    env = environment
    env.reset
    publisher = env.instance_variable_get(:@commands)
    lost = 0
    publisher.define_singleton_method(:publish) { |bytes| (lost += 1) == 1 ? nil : super(bytes) }
    observation, = env.step(tensor([[1.0], [0.0]]))
    assert_equal 2, lost
    env.reset
    assert_equal values(observation), values(env.step(tensor([[1.0], [0.0]]))[0])
  end

  # The usual way of ROS 2: the simulation works in another process.
  def test_server_in_another_process
    skip 'needs RBROS2_BACKEND=ros2' unless RbBridge.backend == 'ros2'
    code = <<~RUBY
      require 'rbros2_mujoco_bridge'
      RbROS2.init
      server = RbROS2MujocoBridge::EnvironmentServer.new('#{CARTPOLE}', name: '#{@server_name}', num_envs: 2)
      RbROS2.spin(server.node)
    RUBY
    paths = $LOAD_PATH.flat_map { |path| ['-I', path] }
    process = Process.spawn(RbConfig.ruby, *paths, '-e', code)
    env = Task.new(server: "/#{@server_name}", name: unique('client'), timeout: 20)
    env.reset
    observation = 10.times.map { env.step(tensor([[1.0], [0.0]]))[0] }.last
    assert_operator values(observation)[0], :>, 0
  ensure
    Process.kill(:KILL, process) && Process.wait(process) if process
  end

  # The promise of the project: another backend, the same numbers.
  def test_both_backends_give_the_same_results
    skip 'needs RBROS2_BACKEND=ros2' unless RbBridge.backend == 'ros2'
    program = File.expand_path('same_results.rb', __dir__)
    paths = $LOAD_PATH.flat_map { |path| ['-I', path] }
    results = %w[emulator ros2].map do |backend|
      IO.popen({ 'RBROS2_BACKEND' => backend }, [RbConfig.ruby, *paths, program, CARTPOLE], &:read)
    end
    assert_match(/\A\h{64} \d+\n\z/, results[0])
    assert_equal(*results)
  end
end
