# frozen_string_literal: true

# Program run on both backends by test_environment.rb. Prints a digest of everything that the program sees
# in 300 steps and the number of the episodes that ended.

require 'digest'
require 'rbros2_mujoco_bridge'
require 'rbros2_torch_bridge'

# Task with short episodes.
class Task < RbROS2TorchBridge::Environment
  def reward(state, action) = state['qpos'].select(1, 0) - action.select(1, 0)
  def terminated(state) = state['qpos'].select(1, 1).abs > 0.2
end

RbROS2.init
RbTorchAI.manual_seed(1)
executor = RbROS2::Executors::SingleThreadedExecutor.new
server = RbROS2MujocoBridge::EnvironmentServer.new(ARGV.fetch(0), num_envs: 4, noise: 0.05)
executor.add_node(server.node)
environment = Task.new(executor:, max_episode_steps: 50)
digest = Digest::SHA256.new
digest << environment.reset(seed: 1)[0].to_bytes
episodes = 0
300.times do
  observation, reward, terminated, truncated, info = environment.step(environment.action_space.sample(4))
  [observation, reward, terminated, truncated].each { |tensor| digest << tensor.to_bytes }
  episodes += info[:done].sum.item if info.key?(:done)
end
puts "#{digest.hexdigest} #{episodes}"
RbROS2.shutdown
