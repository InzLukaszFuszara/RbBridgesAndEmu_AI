# frozen_string_literal: true

require_relative 'helper'
require_relative '../../examples/humanoid_v2'

# The example is compared with the formulas of Gymnasium, calculated here from one simulation of MuJoCo.
class HumanoidV2Test < Minitest::Test
  include BridgeHelpers
  include TensorHelpers

  OBSERVED = %i[qpos qvel cinert cvel qfrc_actuator cfrc_ext].freeze

  def setup
    super
    name = unique('humanoid')
    @server = HumanoidV2.server(num_envs: 2, name:)
    @executor.add_node(@server.node)
    @env = HumanoidV2.new(executor: @executor, server: "/#{name}", name: unique('client'), dtype: :float64)
  end

  def teardown
    @env.close
    @executor.remove_node(@server.node)
    @server.close
  end

  def test_spaces
    observation, = @env.reset(seed: 1)
    assert_equal [[2, 376], [376], [17]],
                 [observation.sizes, @env.observation_space.shape, @env.action_space.shape]
    values(@env.action_space.high).each { |limit| assert_in_delta 0.4, limit, 1e-6 }
    assert_in_delta 0.015, @env.time_step
  end

  def test_steps_follow_gymnasium
    _, info = @env.reset(seed: 1)
    model = @server.batch.model
    data = simulation(model, info[:state])
    before = mass_center(model, data)
    # The second action exceeds the limits: MuJoCo clamps the force, but the cost counts the whole action.
    [0.1, 0.7, -0.2].each do |control|
      results = @env.step(RbTorchAI.full([2, 17], control, dtype: :float64))
      advance(model, data, control)
      after = mass_center(model, data)
      assert_all_in_delta observation(data), values(results[0]).first(376)
      assert_all_in_delta parts(data, control, after - before), info_parts(results.last)
      assert_in_delta parts(data, control, after - before).sum, values(results[1]).first, 1e-6
      before = after
    end
  end

  def test_contact_forces_and_fall
    @env.reset(seed: 1)
    impact = 0.0
    terminated = info = nil
    200.times do
      *, terminated, _, info = @env.step(RbTorchAI.zeros([2, 17], dtype: :float64))
      impact = [impact, *values(info[:reward_impact])].min
      break if info[:done]
    end
    assert_operator impact, :<, 0, 'cfrc_ext has to be calculated'
    fallen = values(terminated).index(1.0)
    refute_nil fallen
    height = values(info[:final_observation].select(1, 0))[fallen]
    refute_includes 1.0..2.0, height
  end

  private

  def simulation(model, state)
    data = MuJoCo.mj_make_data(model)
    data.qpos.replace(values(state['qpos']).first(model.nq))
    data.qvel.replace(values(state['qvel']).first(model.nv))
    MuJoCo.mj_forward(model, data)
    data
  end

  def advance(model, data, control)
    data.ctrl.replace([control] * model.nu)
    5.times { MuJoCo.mj_step(model, data) }
    MuJoCo.mj_forward(model, data)
  end

  def observation(data) = OBSERVED.flat_map { |field| data.public_send(field).to_a.flatten }.drop(2)

  def mass_center(model, data)
    masses = model.body_mass.to_a
    masses.each_with_index.sum { |mass, body| mass * data.xipos.row(body)[0] } / masses.sum
  end

  def parts(data, control, distance)
    impact = 5e-7 * data.cfrc_ext.to_a.flatten.sum { |force| force**2 }
    [1.25 * distance / 0.015, -0.1 * 17 * (control**2), 5.0, -[impact, 10].min]
  end

  def info_parts(info)
    %i[reward_linvel reward_quadctrl reward_alive reward_impact].map { |name| values(info[name]).first }
  end

  def assert_all_in_delta(expected, actual)
    assert_equal expected.size, actual.size
    expected.zip(actual) { |one, other| assert_in_delta one, other, 1e-6 }
  end
end
