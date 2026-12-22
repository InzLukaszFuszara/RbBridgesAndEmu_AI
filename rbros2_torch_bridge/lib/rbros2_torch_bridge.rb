# frozen_string_literal: true

require 'rbtorch_ai'
require 'rbtorch_ai/bytes'
require 'rbbridge'

RbBridge.load_backend

# Connects LibTorch (the +rbtorch_ai+ gem) with ROS 2 (the +rbros2+ gem) or with its emulator.
#
# - Conversions: ROS 2 messages as tensors and back.
# - TensorPublisher, TensorSubscription: tensors on topics, without Ruby numbers.
# - PolicyNode: a model that controls a robot.
# - Environment: simulations for reinforcement learning.
module RbROS2TorchBridge
end

require_relative 'rbros2_torch_bridge/version'
require_relative 'rbros2_torch_bridge/conversions'
require_relative 'rbros2_torch_bridge/tensor_topics'
require_relative 'rbros2_torch_bridge/policy_node'
require_relative 'rbros2_torch_bridge/box'
require_relative 'rbros2_torch_bridge/episode_counter'
require_relative 'rbros2_torch_bridge/environment'
