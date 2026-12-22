# frozen_string_literal: true

require 'rb_mujoco'
require 'rbbridge'

RbBridge.load_backend

# Connects MuJoCo (the +rb_mujoco+ gem) with ROS 2 (the +rbros2+ gem) or with its emulator.
#
# - Conversions: MuJoCo data as ROS 2 messages.
# - SimulationNode: one simulation as a robot with topics and services.
# - EnvironmentServer: many simulations at once for reinforcement learning.
module RbROS2MujocoBridge
  # Raised when MuJoCo reports an error.
  class Error < StandardError; end
end

require_relative 'rbros2_mujoco_bridge/version'
require_relative 'rbros2_mujoco_bridge/model'
require_relative 'rbros2_mujoco_bridge/conversions'
require_relative 'rbros2_mujoco_bridge/simulation_node'
require_relative 'rbros2_mujoco_bridge/batch'
require_relative 'rbros2_mujoco_bridge/environment_server'
