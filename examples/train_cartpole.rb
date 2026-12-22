# frozen_string_literal: true

# Trains a policy with REINFORCE and saves it. The same program works on both backends:
#
#   RBROS2_BACKEND=emulator ruby examples/train_cartpole.rb
#   RBROS2_BACKEND=ros2 ruby examples/train_cartpole.rb
#
# With the name of a server it uses the simulation of examples/environment_server.rb:
#
#   RBROS2_BACKEND=ros2 ruby examples/train_cartpole.rb /mujoco_env

require 'rbros2_mujoco_bridge'
require_relative 'cartpole'
require_relative 'policy'

# REINFORCE with a baseline equal to the mean return of all simulations at the same step.
class Reinforce
  DISCOUNT = 0.98
  HORIZON = 200

  def initialize(environment, policy, learning_rate: 0.02)
    @environment = environment
    @policy = policy
    @optimizer = RbTorchAI::Optim::Adam.new(policy.parameters, lr: learning_rate)
  end

  # Plays one episode in every simulation, improves the policy and returns the mean length of an episode.
  def improve(seed)
    observations, actions, alive, rewards = play(seed)
    update(observations, actions, alive, rewards)
    alive.sum.item / @environment.num_envs
  end

  private

  def play(seed)
    observation, = @environment.reset(seed:)
    alive = RbTorchAI.ones([@environment.num_envs])
    steps = []
    HORIZON.times do
      action = RbTorchAI::NoGradGuard.new { @policy.sample(observation) }
      following, reward, terminated, = @environment.step(action)
      steps << [observation, action, alive, reward * alive]
      observation = following
      alive *= terminated.logical_not
      break if alive.sum.item.zero?
    end
    steps.transpose.map { |tensors| RbTorchAI.stack(tensors) }
  end

  def update(observations, actions, alive, rewards)
    loss = -(@policy.log_probability(observations, actions) * advantage(rewards) * alive).sum / alive.sum
    @optimizer.zero_grad
    loss.backward
    @optimizer.step
  end

  # Better or worse than the other simulations.
  def advantage(rewards)
    sum = RbTorchAI.zeros([@environment.num_envs])
    returns = (rewards.size(0) - 1).downto(0).map { |step| sum = rewards.select(0, step) + (sum * DISCOUNT) }
    returns = RbTorchAI.stack(returns.reverse)
    advantage = returns - returns.mean([1], true)
    advantage / (advantage.std + 1e-6)
  end
end

RbROS2.init
RbTorchAI.manual_seed(1)
executor = RbROS2::Executors::SingleThreadedExecutor.new
if ARGV.empty?
  server = RbROS2MujocoBridge::EnvironmentServer.new(CartPole::MODEL, num_envs: 64, noise: 0.05)
  executor.add_node(server.node)
end
environment = CartPole.new(executor:, server: ARGV.fetch(0, '/mujoco_env'))
policy = GaussianPolicy.new
training = Reinforce.new(environment, policy)
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
Integer(ENV.fetch('ITERATIONS', 61)).times do |iteration|
  length = training.improve(iteration)
  puts format('%<iteration>3d: %<length>.2f steps', iteration:, length:) if (iteration % 5).zero?
end
time = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
puts format('%<backend>s: %<time>.1f s', backend: RbBridge.backend, time:)
RbTorchAI.save(policy, ENV.fetch('POLICY', 'cartpole_policy.pt'))
RbROS2.shutdown
