# frozen_string_literal: true

require_relative 'helper'

class BatchTest < Minitest::Test
  include BridgeHelpers

  def batch(size, **) = RbROS2MujocoBridge::Batch.new(RbROS2MujocoBridge::Model.load(CARTPOLE), size, **)

  def test_simulations_are_independent_and_equal_to_mj_step
    batch = batch(2, fields: %w[qpos time qvel])
    batch.step([1.0, 0.0].pack('E*'), 3)
    moved, still = numbers(batch.state, batch.width)
    data = MuJoCo.mj_make_data(batch.model)
    data.ctrl[0] = 1.0
    3.times { MuJoCo.mj_step(batch.model, data) }
    assert_equal [*data.qpos, data.time, *data.qvel], moved
    assert_equal [0.0, 0.0, data.time, 0.0, 0.0], still
  end

  def test_calculated_fields
    batch = batch(2, fields: %w[xpos qpos])
    assert_equal({ 'xpos' => 3 * batch.model.nbody, 'qpos' => 2 }, batch.columns)
    batch.reset([1], noise: 0.1, random: Random.new(1))
    rows = numbers(batch.state, batch.width)
    assert_equal [[0.0, 0.0], rows[1][3]], [rows[0].last(2), rows[1][-2]]
    refute_in_delta(0.0, rows[1][3])
  end

  def test_errors
    assert_raises(ArgumentError) { batch(1, fields: ['unknown']) }
    assert_raises(ArgumentError) { batch(0) }
    assert_raises(ArgumentError) { batch(2).step([1.0].pack('E')) }
  end
end

class EnvironmentServerTest < Minitest::Test
  include BridgeHelpers

  def setup
    super
    name = unique('env')
    @server = RbROS2MujocoBridge::EnvironmentServer.new(CARTPOLE, name:, num_envs: 2, noise: 0.05)
    @executor.add_node(@server.node)
    topics = RbBridge::Exchange.topics("/#{name}")
    @codec = RbBridge::MultiArray.new(:float64)
    type = RbBridge::Exchange::ARRAY_TYPE
    @commands = @node.create_generic_publisher(topics[:command], type, 10)
    @states = []
    @subscription = @node.create_generic_subscription(topics[:state], type, 10) { |message| @states << message.to_s }
    @specs = []
    @spec = @node.create_subscription('std_msgs/msg/String', topics[:spec], RbBridge::Exchange.spec_qos) do |message|
      @specs << RbBridge::Exchange.load_spec(message.data)
    end
    wait_until { @commands.subscription_count == 1 && @subscription.publisher_count == 1 && @specs.any? }
  end

  def teardown
    @executor.remove_node(@server.node)
    @server.close
  end

  def send_command(sequence, operation, values, seed: nil)
    command = RbBridge::Exchange::Command.new(sequence, operation, seed, [2, 1], values.pack('E*'))
    @states.clear
    wait_until do
      @commands.publish(RbBridge::Exchange.dump_command(@codec, command))
      20.times { @executor.spin_once(RbROS2::Duration.new(0, 10_000_000)) if @states.empty? }
      @states.any?
    end
    RbBridge::Exchange.load_state(@codec, @states.last)
  end

  def test_spec
    spec = @specs.first
    assert_equal [2, { qpos: 2, qvel: 2 }, ['push'], [-1.0], [1.0]],
                 spec.values_at(:num_envs, :columns, :actions, :action_low, :action_high)
  end

  def test_repeated_command_makes_no_step
    send_command(1, RbBridge::Exchange::RESET, [1.0, 1.0], seed: 1)
    first = send_command(2, RbBridge::Exchange::STEP, [1.0, 1.0])
    assert_equal first, send_command(2, RbBridge::Exchange::STEP, [1.0, 1.0])
    refute_equal first.data, send_command(3, RbBridge::Exchange::STEP, [1.0, 1.0]).data
  end

  def test_seed_and_partial_reset
    first = numbers(send_command(1, RbBridge::Exchange::RESET, [1.0, 1.0], seed: 5).data, 4)
    partial = numbers(send_command(2, RbBridge::Exchange::RESET, [0.0, 1.0]).data, 4)
    assert_equal first[0], partial[0]
    refute_equal first[1], partial[1]
    assert_equal first, numbers(send_command(3, RbBridge::Exchange::RESET, [1.0, 1.0], seed: 5).data, 4)
  end
end
