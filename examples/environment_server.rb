# frozen_string_literal: true

# Simulations of a cart in a process of their own, for examples/train_cartpole.rb:
#
#   RBROS2_BACKEND=ros2 ruby examples/environment_server.rb

require 'rbros2_mujoco_bridge'

RbROS2.init
model = File.expand_path('cartpole.xml', __dir__)
server = RbROS2MujocoBridge::EnvironmentServer.new(model, num_envs: 64, noise: 0.05)
begin
  RbROS2.spin(server.node)
rescue Interrupt
  puts 'Stopped'
end
