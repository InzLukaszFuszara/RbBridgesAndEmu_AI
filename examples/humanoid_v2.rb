# frozen_string_literal: true

require 'rbros2_mujoco_bridge'
require 'rbros2_torch_bridge'

# Humanoid-v2 of Gymnasium: a robot with 17 motors learns to run along the x axis without falling.
#
#   executor = RbROS2::Executors::SingleThreadedExecutor.new
#   server = HumanoidV2.server(num_envs: 64)
#   executor.add_node(server.node)
#   env = HumanoidV2.new(executor:)
#
# An observation has 376 numbers: qpos without x and y (22), qvel (23), cinert (140), cvel (84),
# qfrc_actuator (23) and cfrc_ext (84).
class HumanoidV2 < RbROS2TorchBridge::Environment
  MODEL = File.expand_path('humanoid_v2.xml', __dir__)
  FRAME_SKIP = 5
  RESET_NOISE = 0.01
  MAX_EPISODE_STEPS = 1000

  # The observed arrays in their order, and subtree_com, whose first row is the centre of mass of the robot.
  FIELDS = %w[qpos qvel cinert cvel qfrc_actuator cfrc_ext subtree_com].freeze
  OBSERVATIONS = 376

  ALIVE_BONUS = 5.0
  VELOCITY_WEIGHT = 1.25
  CONTROL_COST = 0.1
  IMPACT_COST = 5e-7
  MAX_IMPACT_COST = 10.0

  # Heights of the torso in metres between which the robot stands.
  HEALTHY_HEIGHT = (1.0..2.0)

  # Simulations with the settings of Humanoid-v2; +options+ are passed to the EnvironmentServer.
  def self.server(num_envs: 1, **)
    RbROS2MujocoBridge::EnvironmentServer.new(MODEL, num_envs:, frame_skip: FRAME_SKIP, fields: FIELDS,
                                                     noise: RESET_NOISE, **)
  end

  def initialize(max_episode_steps: MAX_EPISODE_STEPS, **)
    super
  end

  def reset(seed: nil)
    super.tap { |_, info| @position = position(info[:state]) }
  end

  # Adds the parts of the reward to the additional information, under the names used by Gymnasium.
  def step(action)
    super.tap do |*, info|
      @position = position(info[:state])
      info.merge!(@parts)
    end
  end

  # All columns except x and y of the torso and the centre of mass.
  def observation(state) = state.table.narrow(1, 2, OBSERVATIONS)

  def reward(state, action)
    impact = (state['cfrc_ext'].square.sum([1]) * IMPACT_COST).clamp_max(MAX_IMPACT_COST)
    @parts = { reward_linvel: (position(state) - @position) * (VELOCITY_WEIGHT / time_step),
               reward_quadctrl: action.square.sum([1]) * -CONTROL_COST,
               reward_alive: RbTorchAI.full_like(impact, ALIVE_BONUS),
               reward_impact: -impact }
    @parts.values.reduce(:+)
  end

  def terminated(state)
    height = state['qpos'].select(1, 2)
    (height < HEALTHY_HEIGHT.begin).logical_or(height > HEALTHY_HEIGHT.end)
  end

  private

  # Position of the centre of mass along the x axis.
  def position(state) = state['subtree_com'].select(1, 0)
end
