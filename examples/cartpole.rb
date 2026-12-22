# frozen_string_literal: true

require 'rbros2_torch_bridge'

# Balancing of a pole on a cart, shared by the examples.
class CartPole < RbROS2TorchBridge::Environment
  MODEL = File.expand_path('cartpole.xml', __dir__)

  # The angle of the pole in radians and the position of the cart in metres that end an episode.
  MAX_ANGLE = 0.2
  MAX_POSITION = 2.0

  # The best place is an upright pole in the middle of the rail.
  def reward(state, _action)
    position = state['qpos'].abs
    (position.select(1, 0) / -MAX_POSITION) - (position.select(1, 1) / MAX_ANGLE) + 2.0
  end

  def terminated(state)
    position = state['qpos'].abs
    (position.select(1, 0) > MAX_POSITION).logical_or(position.select(1, 1) > MAX_ANGLE)
  end
end
