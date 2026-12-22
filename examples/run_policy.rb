# frozen_string_literal: true

# Balances the pole with the policy saved by examples/train_cartpole.rb. The policy sees only the topics
# joint_states and ctrl, so a real robot may take the place of the simulation.

require 'rbros2_mujoco_bridge'
require 'rbros2_torch_bridge'
require_relative 'policy'

RbROS2.init
model = File.expand_path('cartpole.xml', __dir__)
simulation = RbROS2MujocoBridge::SimulationNode.new(model, rate: 100)
simulation.data.qpos[1] = 0.05
network = GaussianPolicy.new
RbTorchAI.load(network, ENV.fetch('POLICY', 'cartpole_policy.pt'))
policy = RbROS2TorchBridge::PolicyNode.new(network, observation: 'joint_states', action: 'ctrl')
executor = RbROS2::Executors::SingleThreadedExecutor.new
[simulation, policy].each { |part| executor.add_node(part.node) }

angles = []
executor.spin_once while simulation.data.time < 5 && angles.push(simulation.data.qpos[1].abs)
puts format('time %<time>.2f s, largest angle %<angle>.3f rad', time: simulation.data.time, angle: angles.max)
RbROS2.shutdown
